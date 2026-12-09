//! Result of applying one rating to a card.

use super::memory::Memory;

/// Memory state and interval produced by a rating.
#[derive(Clone, Copy, Debug, PartialEq)]
pub(crate) struct Outcome {
    /// Memory state after the review.
    pub(crate) memory: Memory,
    /// Fractional days until the card is due again, exactly as the model
    /// returns it; turning it into a due time belongs to the caller.
    pub(crate) interval_days: f32,
}
