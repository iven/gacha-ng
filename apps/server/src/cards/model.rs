//! Domain values of the card and category operations.

use unicode_normalization::UnicodeNormalization;

use super::error::CardsError;

/// Category every card lands in when the client names none.
pub(crate) const DEFAULT_CATEGORY: &str = "Uncategorized";
/// Page size used when the request omits `limit`.
pub(crate) const DEFAULT_PAGE_SIZE: i64 = 100;
/// Largest page a request may ask for.
pub(crate) const MAX_PAGE_SIZE: i64 = 200;
/// Largest accepted offset, so a scan cannot skip an unbounded number of cards.
const MAX_OFFSET: i64 = 100_000;
/// Longest accepted category name, counted in characters.
const MAX_CATEGORY_CHARS: usize = 100;

/// A category name that passed validation and Unicode normalization.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct CategoryName(String);

impl CategoryName {
    /// Trims, normalizes to NFC and validates `raw`.
    pub(crate) fn parse(raw: &str) -> Result<Self, CardsError> {
        let name: String = raw.trim().nfc().collect();
        if name.is_empty() || name.chars().count() > MAX_CATEGORY_CHARS {
            return Err(CardsError::Invalid);
        }
        if name.starts_with('.') || name.starts_with('_') {
            return Err(CardsError::Invalid);
        }
        if name
            .chars()
            .any(|c| matches!(c, '/' | ':' | '\\') || c.is_control())
        {
            return Err(CardsError::Invalid);
        }
        Ok(Self(name))
    }

    pub(crate) fn as_str(&self) -> &str {
        &self.0
    }

    /// Whether this name denotes the default category, ignoring case.
    pub(crate) fn is_default(&self) -> bool {
        self.0.eq_ignore_ascii_case(DEFAULT_CATEGORY)
    }
}

/// Validated parameters of a card listing request.
#[derive(Debug)]
pub(crate) struct ListCards {
    pub(crate) category: Option<CategoryName>,
    pub(crate) limit: i64,
    pub(crate) offset: i64,
}

impl ListCards {
    /// Parses the raw query parameters, rejecting anything out of range.
    pub(crate) fn new(
        category: Option<&str>,
        limit: Option<&str>,
        offset: Option<&str>,
    ) -> Result<Self, CardsError> {
        let category = category
            .filter(|raw| !raw.is_empty())
            .map(CategoryName::parse)
            .transpose()?;
        let limit = match limit.filter(|raw| !raw.is_empty()) {
            Some(raw) => raw.parse::<i64>().map_err(|_| CardsError::Invalid)?,
            None => DEFAULT_PAGE_SIZE,
        };
        if !(1..=MAX_PAGE_SIZE).contains(&limit) {
            return Err(CardsError::Invalid);
        }
        let offset = match offset.filter(|raw| !raw.is_empty()) {
            Some(raw) => raw.parse::<i64>().map_err(|_| CardsError::Invalid)?,
            None => 0,
        };
        if !(0..=MAX_OFFSET).contains(&offset) {
            return Err(CardsError::Invalid);
        }
        Ok(Self {
            category,
            limit,
            offset,
        })
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(raw: &str) -> Result<String, CardsError> {
        CategoryName::parse(raw).map(|name| name.as_str().to_owned())
    }

    #[test]
    fn trims_and_keeps_the_name() {
        assert_eq!(parse("  Japanese  ").unwrap(), "Japanese");
    }

    #[test]
    fn normalizes_to_nfc() {
        assert_eq!(parse("cafe\u{301}").unwrap(), "caf\u{e9}");
    }

    #[test]
    fn rejects_empty_names() {
        assert!(matches!(parse("   "), Err(CardsError::Invalid)));
    }

    #[test]
    fn rejects_long_names() {
        assert!(parse(&"a".repeat(100)).is_ok());
        assert!(matches!(parse(&"a".repeat(101)), Err(CardsError::Invalid)));
    }

    #[test]
    fn rejects_reserved_prefixes() {
        for raw in [".hidden", "_private"] {
            assert!(matches!(parse(raw), Err(CardsError::Invalid)), "{raw}");
        }
    }

    #[test]
    fn rejects_separators_and_control_characters() {
        for raw in ["a/b", "a:b", "a\\b", "a\u{7}b", "a\nb"] {
            assert!(matches!(parse(raw), Err(CardsError::Invalid)), "{raw:?}");
        }
    }

    #[test]
    fn recognizes_the_default_category() {
        for raw in ["Uncategorized", "uncategorized", " UNCATEGORIZED "] {
            assert!(CategoryName::parse(raw).unwrap().is_default(), "{raw}");
        }
        assert!(!CategoryName::parse("Other").unwrap().is_default());
    }

    #[test]
    fn listing_defaults_to_the_first_page() {
        let list = ListCards::new(None, None, None).unwrap();
        assert_eq!(list.limit, DEFAULT_PAGE_SIZE);
        assert_eq!(list.offset, 0);
        assert!(list.category.is_none());
    }

    #[test]
    fn listing_treats_empty_values_as_absent() {
        let list = ListCards::new(Some(""), Some(""), Some("")).unwrap();
        assert!(list.category.is_none());
        assert_eq!(list.limit, DEFAULT_PAGE_SIZE);
        assert_eq!(list.offset, 0);
    }

    #[test]
    fn listing_accepts_the_largest_page() {
        assert_eq!(ListCards::new(None, Some("200"), None).unwrap().limit, 200);
    }

    #[test]
    fn listing_rejects_out_of_range_pages() {
        for limit in ["0", "201", "-1", "many"] {
            assert!(matches!(
                ListCards::new(None, Some(limit), None),
                Err(CardsError::Invalid)
            ));
        }
        for offset in ["-1", "100001", "many"] {
            assert!(matches!(
                ListCards::new(None, None, Some(offset)),
                Err(CardsError::Invalid)
            ));
        }
    }
}
