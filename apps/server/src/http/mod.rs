//! HTTP endpoints, shared extractors, and the domain-to-HTTP error mapping.

pub(crate) mod card;
pub(crate) mod cards;
pub(crate) mod categories;
pub(crate) mod extract;
pub(crate) mod health;
pub(crate) mod me;
pub(crate) mod readyz;
pub(crate) mod reviews;
pub(crate) mod timeout;

use crate::cards::CardsError;
use crate::error::AppError;

impl From<CardsError> for AppError {
    fn from(error: CardsError) -> Self {
        match error {
            CardsError::NotFound => Self::NotFound,
            CardsError::Conflict => Self::Conflict,
            CardsError::ReviewConflict => Self::ReviewConflict,
            CardsError::Invalid => Self::UnprocessableEntity,
            CardsError::Unavailable => Self::DatabaseUnavailable,
            CardsError::Internal(source) => Self::internal(source),
        }
    }
}
