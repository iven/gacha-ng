//! Failures of the card and category operations.

use std::error::Error;

use tracing::error;

/// Failure of a card or category operation.
#[derive(Debug)]
pub(crate) enum CardsError {
    /// The card or category does not exist for this user.
    NotFound,
    /// A category name collides with another one.
    Conflict,
    /// A category name, a card body or a pagination parameter is invalid.
    Invalid,
    /// The database could not serve the request.
    Unavailable,
    /// The scheduling model rejected a state that should be valid.
    Internal(Box<dyn Error + Send + Sync>),
}

impl CardsError {
    /// Classifies a database failure. Constraint violations carry meaning;
    /// everything else is treated as the database being unavailable.
    pub(crate) fn from_sqlx(error: sqlx::Error) -> Self {
        if let sqlx::Error::RowNotFound = error {
            return Self::NotFound;
        }
        if let sqlx::Error::Database(database) = &error {
            match database.code().as_deref() {
                Some("23503") => return Self::NotFound,
                Some("23505") => return Self::Conflict,
                _ => {}
            }
        }
        error!(error = %error, "card database operation failed");
        Self::Unavailable
    }
}
