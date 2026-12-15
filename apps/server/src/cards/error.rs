//! Failures of the card and category operations.

use std::error::Error;

use sqlx::error::ErrorKind;
use tracing::error;

/// Failure of a card or category operation.
#[derive(Debug)]
pub(crate) enum CardsError {
    /// The card or category does not exist for this user.
    NotFound,
    /// A category name collides with another one.
    Conflict,
    /// A review id was reused for a different payload.
    ReviewConflict,
    /// A category name, a card body, a pagination parameter or a review
    /// timestamp is invalid.
    Invalid,
    /// The database could not serve the request.
    Unavailable,
    /// A condition this service must maintain was violated: a check constraint
    /// fired, or the scheduling model rejected a state that should be valid.
    Internal(Box<dyn Error + Send + Sync>),
}

impl CardsError {
    /// Classifies a database failure by its kind. Constraint violations carry
    /// meaning; everything else is treated as the database being unavailable.
    pub(crate) fn from_sqlx(error: sqlx::Error) -> Self {
        if let sqlx::Error::RowNotFound = error {
            return Self::NotFound;
        }
        let kind = match &error {
            sqlx::Error::Database(database) => Some(database.kind()),
            _ => None,
        };
        if kind == Some(ErrorKind::ForeignKeyViolation) {
            return Self::NotFound;
        }
        if kind == Some(ErrorKind::UniqueViolation) {
            return Self::Conflict;
        }
        if kind == Some(ErrorKind::CheckViolation) {
            // The check constraints of the schema guard invariants this service
            // maintains, so a violation is a bug here rather than a bad request.
            // `AppError::Internal` logs it once, with the constraint name in the
            // source chain.
            return Self::Internal(Box::new(error));
        }
        error!(error = %error, "card database operation failed");
        Self::Unavailable
    }
}
