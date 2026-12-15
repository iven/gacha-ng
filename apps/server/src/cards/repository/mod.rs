//! SQL for the card, category, review and scheduling operations. Every
//! statement of the context lives in this module and its children.

mod cards;
mod categories;
mod reviews;
mod scheduling;

pub(crate) use cards::{create, delete, get, list, update};
pub(crate) use categories::{create_category, delete_category, list_categories, rename_category};
pub(crate) use reviews::{find_review, insert_review, latest_reviewed_at};
pub(crate) use scheduling::{
    apply_review, current_time, lock_card, mark_seen, queue_cards, queue_counts, queue_due,
    queue_fallback, touch_last_seen,
};

use std::future::Future;
use std::time::Duration;

use chrono::{DateTime, Utc};
use uuid::Uuid;

use super::error::CardsError;
use super::queue::{QueueCard, QueueCounts, SchedulingRow};
use super::view::{CardView, ScheduledCard};

/// Upper bound on a single read, in addition to the statement timeout.
const QUERY_TIMEOUT: Duration = Duration::from_secs(5);

#[derive(sqlx::FromRow)]
pub(super) struct CardRow {
    pub(super) id: Uuid,
    pub(super) body: String,
    pub(super) category: String,
    pub(super) updated_at: DateTime<Utc>,
}

impl From<CardRow> for CardView {
    fn from(row: CardRow) -> Self {
        Self {
            id: row.id,
            body: row.body,
            category: row.category,
            updated_at: row.updated_at,
        }
    }
}

#[derive(sqlx::FromRow)]
pub(super) struct CardPageRow {
    pub(super) id: Option<Uuid>,
    pub(super) body: Option<String>,
    pub(super) category: Option<String>,
    pub(super) updated_at: Option<DateTime<Utc>>,
    pub(super) total: i64,
}

/// The scheduling columns of one card, as the queue ranks it.
#[derive(sqlx::FromRow)]
pub(super) struct CardScheduleRow {
    pub(super) id: Uuid,
    pub(super) due: Option<DateTime<Utc>>,
    pub(super) stability: Option<f32>,
    pub(super) difficulty: Option<f32>,
    pub(super) stability_fast: Option<f32>,
    pub(super) last_reviewed_at: Option<DateTime<Utc>>,
    pub(super) last_seen: Option<DateTime<Utc>>,
    pub(super) created_at: DateTime<Utc>,
}

impl From<&CardScheduleRow> for SchedulingRow {
    fn from(row: &CardScheduleRow) -> Self {
        Self {
            id: row.id,
            due: row.due,
            stability: row.stability,
            difficulty: row.difficulty,
            stability_fast: row.stability_fast,
            last_seen: row.last_seen,
            created_at: row.created_at,
        }
    }
}

/// One card of `user` with its scheduling state and its content, as a review
/// writes it.
#[derive(sqlx::FromRow)]
pub(super) struct LockedCardRow {
    #[sqlx(flatten)]
    pub(super) schedule: CardScheduleRow,
    pub(super) body: String,
    pub(super) category: String,
}

impl LockedCardRow {
    pub(super) fn into_scheduled(self, now: DateTime<Utc>) -> ScheduledCard {
        let is_due = self.schedule.due.is_none_or(|due| due <= now);
        ScheduledCard {
            id: self.schedule.id,
            body: self.body,
            category: self.category,
            due: self.schedule.due,
            is_due,
        }
    }
}

/// The counts behind the queue, in one row.
#[derive(sqlx::FromRow)]
pub(super) struct QueueCountRow {
    pub(super) total: i64,
    pub(super) due: i64,
    pub(super) new: i64,
}

impl From<QueueCountRow> for QueueCounts {
    fn from(row: QueueCountRow) -> Self {
        Self {
            total: row.total,
            due: row.due,
            new: row.new,
        }
    }
}

#[derive(sqlx::FromRow)]
pub(super) struct QueueCardRow {
    pub(super) id: Uuid,
    pub(super) body: String,
    pub(super) category: String,
}

impl From<QueueCardRow> for QueueCard {
    fn from(row: QueueCardRow) -> Self {
        Self {
            id: row.id,
            body: row.body,
            category: row.category,
        }
    }
}

/// One accepted review event.
#[derive(sqlx::FromRow)]
pub(super) struct ReviewRow {
    pub(super) card_id: Uuid,
    pub(super) rating: i16,
    pub(super) reviewed_at: DateTime<Utc>,
}

pub(super) async fn with_timeout<T>(
    future: impl Future<Output = Result<T, sqlx::Error>>,
) -> Result<T, CardsError> {
    match tokio::time::timeout(QUERY_TIMEOUT, future).await {
        Ok(result) => result.map_err(CardsError::from_sqlx),
        Err(_) => Err(CardsError::Unavailable),
    }
}
