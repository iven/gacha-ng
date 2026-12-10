//! Parameters of a review queue request.

use crate::cards::error::CardsError;

use super::page_size::parse_query_limit;

/// Validated parameters of a review queue request.
#[derive(Debug)]
pub(crate) struct ListQueue {
    pub(crate) limit: i64,
}

impl ListQueue {
    /// Parses the raw `limit` query parameter.
    pub(crate) fn new(limit: Option<&str>) -> Result<Self, CardsError> {
        Ok(Self {
            limit: parse_query_limit(limit)?,
        })
    }
}
