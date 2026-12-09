//! Card bodies accepted by the write endpoints.

use crate::cards::error::CardsError;

/// Longest accepted card body, counted in characters.
pub(crate) const MAX_BODY_CHARS: usize = 1024;

/// A card body that passed validation.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct CardBody(String);

impl CardBody {
    /// Validates `raw`; the empty body is allowed.
    pub(crate) fn parse(raw: String) -> Result<Self, CardsError> {
        if raw.chars().count() > MAX_BODY_CHARS {
            return Err(CardsError::Invalid);
        }
        Ok(Self(raw))
    }

    pub(crate) fn into_string(self) -> String {
        self.0
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_the_empty_body() {
        assert_eq!(CardBody::parse(String::new()).unwrap().into_string(), "");
    }

    #[test]
    fn counts_characters_not_bytes() {
        let raw = "字".repeat(MAX_BODY_CHARS);
        assert!(CardBody::parse(raw).is_ok());
    }

    #[test]
    fn rejects_bodies_over_the_limit() {
        assert!(matches!(
            CardBody::parse("字".repeat(MAX_BODY_CHARS + 1)),
            Err(CardsError::Invalid)
        ));
    }
}
