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

/// A card as returned by the review endpoints, with its schedule.
#[derive(Serialize, ToSchema)]
pub(crate) struct ScheduledCard {
    /// Server-generated card identifier.
    pub(crate) id: Uuid,
    /// Markdown body of the card.
    pub(crate) body: String,
    /// Category the card belongs to.
    pub(crate) category: String,
    /// When the card is due again; null for a card that was never reviewed.
    pub(crate) due: Option<DateTime<Utc>>,
    /// Whether the card is due now.
    pub(crate) is_due: bool,
}

/// One page of the review queue plus the counts behind it.
#[derive(Serialize, ToSchema)]
pub(crate) struct ReviewQueue {
    pub(crate) items: Vec<ScheduledCard>,
    /// Number of cards the user has.
    pub(crate) total: i64,
    /// Number of cards that are due now.
    pub(crate) due: i64,
    /// Number of cards that have never been reviewed.
    pub(crate) new: i64,
}
