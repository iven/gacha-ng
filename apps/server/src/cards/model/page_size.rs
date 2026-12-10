//! Page size accepted by the list-like endpoints.

use crate::cards::error::CardsError;

/// Page size used when the request omits `limit`.
pub(crate) const DEFAULT_PAGE_SIZE: i64 = 100;
/// Largest page a request may ask for.
pub(crate) const MAX_PAGE_SIZE: i64 = 200;

/// Parses the raw `limit` query parameter, rejecting anything out of range.
///
/// `None` and the empty string mean the default; a non-numeric value is the
/// same 422 as an out-of-range one.
pub(crate) fn parse_query_limit(raw: Option<&str>) -> Result<i64, CardsError> {
    let limit = match raw.filter(|raw| !raw.is_empty()) {
        Some(raw) => raw.parse::<i64>().map_err(|_| CardsError::Invalid)?,
        None => DEFAULT_PAGE_SIZE,
    };
    if !(1..=MAX_PAGE_SIZE).contains(&limit) {
        return Err(CardsError::Invalid);
    }
    Ok(limit)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn defaults_to_the_default_page() {
        assert_eq!(parse_query_limit(None).unwrap(), DEFAULT_PAGE_SIZE);
        assert_eq!(parse_query_limit(Some("")).unwrap(), DEFAULT_PAGE_SIZE);
    }

    #[test]
    fn accepts_the_largest_page() {
        assert_eq!(parse_query_limit(Some("200")).unwrap(), MAX_PAGE_SIZE);
    }

    #[test]
    fn rejects_out_of_range_pages() {
        for limit in ["0", "201", "-1", "many"] {
            assert!(
                matches!(parse_query_limit(Some(limit)), Err(CardsError::Invalid)),
                "{limit}"
            );
        }
    }
}
