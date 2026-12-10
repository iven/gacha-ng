//! Orchestration of the review operations: the queue read, "next card" and a
//! submitted review.

use std::io;

use chrono::Duration;
use sqlx::PgPool;
use uuid::Uuid;

use super::CardsError;
use super::model::{ListQueue, Memory, ReviewSubmission};
use super::queue;
use super::repository::{self, ReviewRow};
use super::scheduler::{self, Scheduler};
use super::view::{ReviewQueue, ScheduledCard};
use crate::db;

/// How far a client clock may differ from the server's when it timestamps a
/// review.
const CLOCK_TOLERANCE: Duration = Duration::minutes(5);

/// Returns the cards to review now, ordered by the scheduler.
///
/// The whole read runs in one transaction so the counts, the page and its
/// bodies come from the same connection; it writes nothing.
pub(super) async fn queue(
    pool: &PgPool,
    scheduler: &Scheduler,
    user: Uuid,
    list: ListQueue,
) -> Result<ReviewQueue, CardsError> {
    let mut tx = db::begin(pool).await.map_err(CardsError::from_sqlx)?;
    let now = repository::current_time(&mut tx).await?;
    let counts = repository::queue_counts(&mut tx, user, now).await?;
    let due = repository::queue_due(&mut tx, user, now).await?;
    let mut page = queue::rank_due(&due, now, scheduler, list.limit);

    let remaining = list.limit - page.len() as i64;
    let fallback = if remaining > 0 {
        repository::queue_fallback(&mut tx, user, now, remaining).await?
    } else {
        Vec::new()
    };
    page.extend(fallback.iter());

    let ids: Vec<Uuid> = page.iter().map(|row| row.id).collect();
    let cards = repository::queue_cards(&mut tx, user, &ids).await?;
    tx.commit().await.map_err(CardsError::from_sqlx)?;
    Ok(ReviewQueue {
        items: queue::assemble(&page, cards, now),
        total: counts.total,
        due: counts.due,
        new: counts.new,
    })
}

/// Records that the user moved past a card ("next card").
pub(super) async fn seen(pool: &PgPool, user: Uuid, id: Uuid) -> Result<(), CardsError> {
    repository::mark_seen(pool, user, id).await
}

/// Records a review of a card and reschedules it.
///
/// Returns the card and whether the review was newly recorded; a retry of an
/// already recorded review returns the current card instead.
pub(super) async fn review(
    pool: &PgPool,
    scheduler: &Scheduler,
    user: Uuid,
    id: Uuid,
    submission: ReviewSubmission,
) -> Result<(ScheduledCard, bool), CardsError> {
    let mut tx = db::begin(pool).await.map_err(CardsError::from_sqlx)?;
    let locked = repository::lock_card(&mut tx, user, id)
        .await?
        .ok_or(CardsError::NotFound)?;
    let now = repository::current_time(&mut tx).await?;

    if let Some(existing) = repository::find_review(&mut tx, user, submission.review_id).await? {
        return replay(existing, id, &submission, locked.into_scheduled(now));
    }

    let reviewed_at = submission.reviewed_at;
    if reviewed_at < locked.schedule.created_at - CLOCK_TOLERANCE
        || reviewed_at > now + CLOCK_TOLERANCE
    {
        return Err(CardsError::Invalid);
    }

    let latest = repository::latest_reviewed_at(&mut tx, user, id).await?;
    if !repository::insert_review(&mut tx, user, id, &submission).await? {
        // The review id was recorded concurrently by another request; the row
        // cannot be missing after a conflict.
        let existing = repository::find_review(&mut tx, user, submission.review_id)
            .await?
            .ok_or_else(|| {
                CardsError::Internal(Box::new(io::Error::other(
                    "a review id conflicted but cannot be read back",
                )))
            })?;
        return replay(existing, id, &submission, locked.into_scheduled(now));
    }

    let card = if latest.is_some_and(|latest| reviewed_at <= latest) {
        // An event older than one already applied: keep the schedule as it is
        // and leave the event for a future recomputation.
        locked.into_scheduled(now)
    } else if locked.schedule.due.is_some_and(|due| reviewed_at < due) {
        // Reviewed before it was due: the card was seen, the schedule waits.
        repository::touch_last_seen(&mut tx, user, id, reviewed_at)
            .await?
            .into_scheduled(now)
    } else {
        let base = locked
            .schedule
            .last_reviewed_at
            .unwrap_or(locked.schedule.created_at);
        let days = scheduler::elapsed_days(base, reviewed_at);
        let memory = Memory::from_columns(
            locked.schedule.stability,
            locked.schedule.difficulty,
            locked.schedule.stability_fast,
        );
        let outcome = scheduler.next(memory.as_ref(), days, submission.rating)?;
        let seconds = (outcome.interval_days * scheduler::SECONDS_PER_DAY as f32)
            .round()
            .max(1.0) as i64;
        let due = reviewed_at + Duration::seconds(seconds);
        repository::apply_review(&mut tx, user, id, &outcome.memory, due, reviewed_at)
            .await?
            .into_scheduled(now)
    };

    tx.commit().await.map_err(CardsError::from_sqlx)?;
    Ok((card, true))
}

/// Answers a request whose review id was already recorded: the same payload is a
/// retry, a different one is a client that reused an id.
fn replay(
    existing: ReviewRow,
    card_id: Uuid,
    submission: &ReviewSubmission,
    current: ScheduledCard,
) -> Result<(ScheduledCard, bool), CardsError> {
    let same_payload = existing.card_id == card_id
        && existing.rating == i16::from(submission.rating)
        && existing.reviewed_at == submission.reviewed_at;
    if same_payload {
        Ok((current, false))
    } else {
        Err(CardsError::ReviewConflict)
    }
}
