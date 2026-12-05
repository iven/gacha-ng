//! SQL for the card and category operations. Every statement lives here.

mod cards;
mod categories;

pub(crate) use cards::{create, delete, get, list, update};
pub(crate) use categories::{create_category, delete_category, list_categories, rename_category};

use std::future::Future;
use std::time::Duration;

use chrono::{DateTime, Utc};
use uuid::Uuid;

use super::error::CardsError;
use super::view::CardView;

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

pub(super) async fn with_timeout<T>(
    future: impl Future<Output = Result<T, sqlx::Error>>,
) -> Result<T, CardsError> {
    match tokio::time::timeout(QUERY_TIMEOUT, future).await {
        Ok(result) => result.map_err(CardsError::from_sqlx),
        Err(_) => Err(CardsError::Unavailable),
    }
}
