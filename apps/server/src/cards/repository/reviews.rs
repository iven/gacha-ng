//! SQL for the review events of `card_reviews`.

use chrono::{DateTime, Utc};
use sqlx::{Postgres, Transaction};
use uuid::Uuid;

use super::ReviewRow;
use crate::cards::error::CardsError;
use crate::cards::model::ReviewSubmission;

/// Reads the event `review_id` of `user`, if it was recorded before.
pub(crate) async fn find_review(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    review_id: Uuid,
) -> Result<Option<ReviewRow>, CardsError> {
    sqlx::query_as::<_, ReviewRow>(
        "select card_id, rating, reviewed_at
         from card_reviews
         where user_id = $1 and review_id = $2",
    )
    .bind(user)
    .bind(review_id)
    .fetch_optional(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)
}

/// Reads the latest rating time of a card, before the current one is recorded.
pub(crate) async fn latest_reviewed_at(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    card_id: Uuid,
) -> Result<Option<DateTime<Utc>>, CardsError> {
    sqlx::query_scalar::<_, Option<DateTime<Utc>>>(
        "select max(reviewed_at)
         from card_reviews
         where user_id = $1 and card_id = $2",
    )
    .bind(user)
    .bind(card_id)
    .fetch_one(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)
}

/// Records the event of a submission. Returns false when the review id was
/// already used, in which case nothing is written.
pub(crate) async fn insert_review(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    card_id: Uuid,
    submission: &ReviewSubmission,
) -> Result<bool, CardsError> {
    let result = sqlx::query(
        "insert into card_reviews (user_id, review_id, card_id, rating, reviewed_at)
         values ($1, $2, $3, $4, $5)
         on conflict (user_id, review_id) do nothing",
    )
    .bind(user)
    .bind(submission.review_id)
    .bind(card_id)
    .bind(i16::from(submission.rating))
    .bind(submission.reviewed_at)
    .execute(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)?;
    Ok(result.rows_affected() == 1)
}
