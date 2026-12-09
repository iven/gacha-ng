//! Category names accepted by the write endpoints.

use unicode_normalization::UnicodeNormalization;

use crate::cards::error::CardsError;

/// Category every card lands in when the client names none.
pub(crate) const DEFAULT_CATEGORY: &str = "Uncategorized";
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
}
