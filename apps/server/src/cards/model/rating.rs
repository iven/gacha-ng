//! Ratings a review can submit.

/// How well the user recalled a card.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Rating {
    Again,
    Hard,
    Good,
    Easy,
}

impl From<Rating> for i16 {
    fn from(rating: Rating) -> Self {
        match rating {
            Rating::Again => 1,
            Rating::Hard => 2,
            Rating::Good => 3,
            Rating::Easy => 4,
        }
    }
}
