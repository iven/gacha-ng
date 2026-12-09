//! Ratings a review can submit.

/// How well the user recalled a card.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Rating {
    Again,
    Hard,
    Good,
    Easy,
}
