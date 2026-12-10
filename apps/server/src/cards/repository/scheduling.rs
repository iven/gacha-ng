//! SQL for the scheduling columns of a card.

use chrono::{DateTime, Utc};
use sqlx::postgres::PgPool;
use sqlx::{Postgres, Transaction};
use uuid::Uuid;

use super::{CardScheduleRow, LockedCardRow, QueueCardRow, QueueCountRow, with_timeout};
use crate::cards::error::CardsError;
use crate::cards::model::Memory;
use crate::cards::queue::{QueueCard, QueueCounts, SchedulingRow};

/// Counts the cards of `user`: all of them, those due at `now`, and those never
/// reviewed.
///
/// The database counts them, so a queue request returns only these numbers
/// instead of every card; the count itself still reads the cards of the user.
pub(crate) async fn queue_counts(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    now: DateTime<Utc>,
) -> Result<QueueCounts, CardsError> {
    let row = sqlx::query_as::<_, QueueCountRow>(
        "select count(*) as total,
                count(*) filter (where due is null or due <= $2) as due,
                count(*) filter (where stability is null) as new
         from cards
         where user_id = $1",
    )
    .bind(user)
    .bind(now)
    .fetch_one(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)?;
    Ok(row.into())
}

/// Reads the scheduling columns of the cards due at `now`, for ranking.
pub(crate) async fn queue_due(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    now: DateTime<Utc>,
) -> Result<Vec<SchedulingRow>, CardsError> {
    let rows = sqlx::query_as::<_, CardScheduleRow>(
        "select id, due, stability, difficulty, stability_fast,
                last_reviewed_at, last_seen, created_at
         from cards
         where user_id = $1 and (due is null or due <= $2)",
    )
    .bind(user)
    .bind(now)
    .fetch_all(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)?;
    Ok(rows.iter().map(SchedulingRow::from).collect())
}

/// Reads the cards that fill a page with too few due cards: those waited
/// longest since they were last shown, with `created_at` standing in for a card
/// never shown.
///
/// The order is the index's order, so the database reads only the page instead
/// of sorting the cards of the user.
pub(crate) async fn queue_fallback(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    now: DateTime<Utc>,
    limit: i64,
) -> Result<Vec<SchedulingRow>, CardsError> {
    let rows = sqlx::query_as::<_, CardScheduleRow>(
        "select id, due, stability, difficulty, stability_fast,
                last_reviewed_at, last_seen, created_at
         from cards
         where user_id = $1 and due > $2
         order by coalesce(last_seen, created_at), id
         limit $3",
    )
    .bind(user)
    .bind(now)
    .bind(limit)
    .fetch_all(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)?;
    Ok(rows.iter().map(SchedulingRow::from).collect())
}

/// Reads the content of the cards of this queue page.
pub(crate) async fn queue_cards(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    ids: &[Uuid],
) -> Result<Vec<QueueCard>, CardsError> {
    let rows = sqlx::query_as::<_, QueueCardRow>(
        "select id, body, category
         from cards
         where user_id = $1 and id = any($2)",
    )
    .bind(user)
    .bind(ids)
    .fetch_all(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)?;
    Ok(rows.into_iter().map(QueueCard::from).collect())
}

/// Locks one card of `user` for the rest of the transaction.
pub(crate) async fn lock_card(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    id: Uuid,
) -> Result<Option<LockedCardRow>, CardsError> {
    sqlx::query_as::<_, LockedCardRow>(
        "select id, body, category, due, stability, difficulty, stability_fast,
                last_reviewed_at, last_seen, created_at
         from cards
         where user_id = $1 and id = $2
         for update",
    )
    .bind(user)
    .bind(id)
    .fetch_optional(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)
}

/// Reads the current time of the database, the clock every scheduling decision
/// of the request uses.
pub(crate) async fn current_time(
    tx: &mut Transaction<'_, Postgres>,
) -> Result<DateTime<Utc>, CardsError> {
    let now = sqlx::query_scalar::<_, DateTime<Utc>>("select now()")
        .fetch_one(&mut **tx)
        .await
        .map_err(CardsError::from_sqlx)?;
    Ok(now)
}

/// Records a "next card" on a card of `user`. Only `last_seen` moves.
pub(crate) async fn mark_seen(pool: &PgPool, user: Uuid, id: Uuid) -> Result<(), CardsError> {
    let result = with_timeout(
        sqlx::query(
            "update cards
             set last_seen = greatest(last_seen, now())
             where user_id = $1 and id = $2",
        )
        .bind(user)
        .bind(id)
        .execute(pool),
    )
    .await?;
    if result.rows_affected() == 0 {
        return Err(CardsError::NotFound);
    }
    Ok(())
}

/// Moves `last_seen` of a locked card forward to `seen_at`.
pub(crate) async fn touch_last_seen(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    id: Uuid,
    seen_at: DateTime<Utc>,
) -> Result<LockedCardRow, CardsError> {
    sqlx::query_as::<_, LockedCardRow>(
        "update cards
         set last_seen = greatest(last_seen, $3)
         where user_id = $1 and id = $2
         returning id, body, category, due, stability, difficulty, stability_fast,
                   last_reviewed_at, last_seen, created_at",
    )
    .bind(user)
    .bind(id)
    .bind(seen_at)
    .fetch_one(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)
}

/// Writes the new schedule of a locked card after an accepted review.
pub(crate) async fn apply_review(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    id: Uuid,
    memory: &Memory,
    due: DateTime<Utc>,
    reviewed_at: DateTime<Utc>,
) -> Result<LockedCardRow, CardsError> {
    sqlx::query_as::<_, LockedCardRow>(
        "update cards
         set due = $3, stability = $4, difficulty = $5, stability_fast = $6,
             last_reviewed_at = $7,
             last_seen = greatest(last_seen, $7)
         where user_id = $1 and id = $2
         returning id, body, category, due, stability, difficulty, stability_fast,
                   last_reviewed_at, last_seen, created_at",
    )
    .bind(user)
    .bind(id)
    .bind(due)
    .bind(memory.stability)
    .bind(memory.difficulty)
    .bind(memory.stability_fast)
    .bind(reviewed_at)
    .fetch_one(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)
}
