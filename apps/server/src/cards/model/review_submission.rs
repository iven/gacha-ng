//! A rating submitted for a card.

use chrono::{DateTime, SubsecRound, Utc};
use uuid::Uuid;

use crate::cards::error::CardsError;

use super::rating::Rating;

/// A validated review submitted by the client.
#[derive(Debug)]
pub(crate) struct ReviewSubmission {
    /// Client-generated id that makes a retry idempotent.
    pub(crate) review_id: Uuid,
    /// How well the user recalled the card.
    pub(crate) rating: Rating,
    /// When the user reviewed the card, by the client's clock.
    pub(crate) reviewed_at: DateTime<Utc>,
}

impl ReviewSubmission {
    /// Validates the raw rating of a submission.
    pub(crate) fn parse(
        review_id: Uuid,
        rating: i16,
        reviewed_at: DateTime<Utc>,
    ) -> Result<Self, CardsError> {
        let rating = match rating {
            1 => Rating::Again,
            2 => Rating::Hard,
            3 => Rating::Good,
            4 => Rating::Easy,
            _ => return Err(CardsError::Invalid),
        };
        // The database stores microseconds; truncating here keeps the value
        // submitted equal to the value a replay reads back.
        Ok(Self {
            review_id,
            rating,
            reviewed_at: reviewed_at.trunc_subsecs(6),
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(rating: i16) -> Result<ReviewSubmission, CardsError> {
        ReviewSubmission::parse(Uuid::nil(), rating, Utc::now())
    }

    #[test]
    fn maps_each_rating() {
        for (raw, expected) in [
            (1, Rating::Again),
            (2, Rating::Hard),
            (3, Rating::Good),
            (4, Rating::Easy),
        ] {
            assert_eq!(parse(raw).unwrap().rating, expected, "{raw}");
        }
    }

    #[test]
    fn rejects_ratings_outside_the_range() {
        for raw in [0, 5, -1, 255] {
            assert!(matches!(parse(raw), Err(CardsError::Invalid)), "{raw}");
        }
    }

    #[test]
    fn truncates_the_timestamp_to_the_stored_precision() {
        let reviewed_at = DateTime::parse_from_rfc3339("2026-12-09T18:00:00.123456789Z")
            .unwrap()
            .to_utc();
        let submission = ReviewSubmission::parse(Uuid::nil(), 3, reviewed_at).unwrap();
        assert_eq!(submission.reviewed_at, reviewed_at.trunc_subsecs(6));
        assert_ne!(submission.reviewed_at, reviewed_at);
    }
}
