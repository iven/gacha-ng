//! Response bodies of the card and category endpoints.

use chrono::{DateTime, Utc};
use serde::Serialize;
use utoipa::ToSchema;
use uuid::Uuid;

/// A card as returned by the API.
#[derive(Serialize, ToSchema)]
pub(crate) struct CardView {
    /// Server-generated card identifier.
    pub(crate) id: Uuid,
    /// Markdown body of the card.
    pub(crate) body: String,
    /// Category the card belongs to.
    pub(crate) category: String,
    /// Last time the card content or category changed.
    pub(crate) updated_at: DateTime<Utc>,
}

/// One page of cards plus the number of cards matching the filter.
#[derive(Serialize, ToSchema)]
pub(crate) struct CardPage {
    pub(crate) items: Vec<CardView>,
    pub(crate) total: i64,
}
