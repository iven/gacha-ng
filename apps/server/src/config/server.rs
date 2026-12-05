//! Server configuration.

use std::env::{self, VarError};
use std::net::{IpAddr, Ipv4Addr, SocketAddr};

use axum::http::Uri;
use axum::http::uri::Scheme;

use super::{ConfigError, PORT_ENV, required};

const DATABASE_URL_ENV: &str = "DATABASE_URL";
const SUPABASE_URL_ENV: &str = "SUPABASE_URL";
const DEFAULT_BIND_ADDR: SocketAddr = SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 8080);

/// Server configuration.
pub struct Config {
    pub bind_addr: SocketAddr,
    database_url: String,
    supabase_url: String,
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        Self::from_lookup(|key| env::var(key))
    }

    /// Builds the configuration from `lookup`. A `PORT` value binds the
    /// wildcard address, as containers require; without it the server listens
    /// on [`DEFAULT_BIND_ADDR`] for local runs. `DATABASE_URL` and
    /// `SUPABASE_URL` are required.
    fn from_lookup(lookup: impl Fn(&str) -> Result<String, VarError>) -> Result<Self, ConfigError> {
        let bind_addr = match lookup(PORT_ENV) {
            Ok(raw) => {
                let port: u16 = raw.parse().map_err(ConfigError::InvalidPort)?;
                if port == 0 {
                    return Err(ConfigError::ZeroPort);
                }
                SocketAddr::from(([0, 0, 0, 0], port))
            }
            Err(VarError::NotPresent) => DEFAULT_BIND_ADDR,
            Err(VarError::NotUnicode(_)) => return Err(ConfigError::NotUnicode(PORT_ENV)),
        };
        let database_url = required(&lookup, DATABASE_URL_ENV)?;
        let supabase_url = parse_origin(&required(&lookup, SUPABASE_URL_ENV)?)?;
        Ok(Self {
            bind_addr,
            database_url,
            supabase_url,
        })
    }

    /// Postgres connection string used by the application.
    pub(crate) fn database_url(&self) -> &str {
        &self.database_url
    }

    /// Base URL of the Supabase project, normalized to `https://host[:port]`.
    pub fn supabase_url(&self) -> &str {
        &self.supabase_url
    }
}

/// Parses an https origin, rejecting anything that could make the derived
/// issuer or JWKS URL point somewhere else. The result drops a trailing slash
/// and lowercases the host.
fn parse_origin(value: &str) -> Result<String, ConfigError> {
    let invalid = || ConfigError::InvalidUrl(SUPABASE_URL_ENV);
    let value = value.trim().trim_end_matches('/');
    let uri: Uri = value.parse().map_err(|_| invalid())?;
    if uri.scheme() != Some(&Scheme::HTTPS) || !matches!(uri.path(), "" | "/") {
        return Err(invalid());
    }
    if uri.query().is_some() {
        return Err(invalid());
    }
    let authority = uri.authority().ok_or_else(invalid)?;
    if authority.as_str().contains('@') {
        return Err(invalid());
    }
    let host = uri.host().ok_or_else(invalid)?.to_ascii_lowercase();
    // Supabase signs `iss` without the default https port, so `:443` must not
    // survive normalization or every token would fail the issuer check.
    Ok(match uri.port_u16() {
        Some(443) | None => format!("https://{host}"),
        Some(port) => format!("https://{host}:{port}"),
    })
}

#[cfg(test)]
mod tests {
    use std::env::VarError;
    use std::ffi::OsString;

    use super::super::test_support::{lookup, vars};
    use super::*;

    const BASE_URL: &str = "https://bhhhsgdsupmpdefcvuva.supabase.co";

    fn config_from(pairs: &[(&str, &str)]) -> Result<Config, ConfigError> {
        Config::from_lookup(lookup(&vars(pairs)))
    }

    #[test]
    fn defaults_when_port_is_unset() {
        let config = config_from(&[
            ("DATABASE_URL", "postgres://localhost/gacha"),
            ("SUPABASE_URL", BASE_URL),
        ])
        .unwrap();
        assert_eq!(config.bind_addr, SocketAddr::from(([127, 0, 0, 1], 8080)));
    }

    #[test]
    fn binds_wildcard_when_port_is_set() {
        let config = config_from(&[
            ("PORT", "9000"),
            ("DATABASE_URL", "postgres://localhost/gacha"),
            ("SUPABASE_URL", BASE_URL),
        ])
        .unwrap();
        assert_eq!(config.bind_addr, SocketAddr::from(([0, 0, 0, 0], 9000)));
    }

    #[test]
    fn rejects_non_numeric_port() {
        let result = config_from(&[
            ("PORT", "not-a-port"),
            ("DATABASE_URL", "postgres://localhost/gacha"),
            ("SUPABASE_URL", BASE_URL),
        ]);
        assert!(matches!(result, Err(ConfigError::InvalidPort(_))));
    }

    #[test]
    fn rejects_zero_port() {
        let result = config_from(&[
            ("PORT", "0"),
            ("DATABASE_URL", "postgres://localhost/gacha"),
            ("SUPABASE_URL", BASE_URL),
        ]);
        assert!(matches!(result, Err(ConfigError::ZeroPort)));
    }

    #[test]
    fn rejects_non_unicode_value() {
        let result = Config::from_lookup(|_| Err(VarError::NotUnicode(OsString::from("x"))));
        assert!(matches!(result, Err(ConfigError::NotUnicode(_))));
    }

    #[test]
    fn rejects_missing_database_url() {
        let result = config_from(&[("SUPABASE_URL", BASE_URL)]);
        assert!(matches!(result, Err(ConfigError::Missing("DATABASE_URL"))));
    }

    #[test]
    fn rejects_empty_database_url() {
        let result = config_from(&[("DATABASE_URL", "  "), ("SUPABASE_URL", BASE_URL)]);
        assert!(matches!(result, Err(ConfigError::Empty("DATABASE_URL"))));
    }

    #[test]
    fn rejects_non_unicode_database_url() {
        let result = Config::from_lookup(|key| match key {
            "DATABASE_URL" => Err(VarError::NotUnicode(OsString::from("x"))),
            "SUPABASE_URL" => Ok(BASE_URL.to_owned()),
            _ => Err(VarError::NotPresent),
        });
        assert!(matches!(
            result,
            Err(ConfigError::NotUnicode("DATABASE_URL"))
        ));
    }

    #[test]
    fn rejects_missing_supabase_url() {
        let result = config_from(&[("DATABASE_URL", "postgres://localhost/gacha")]);
        assert!(matches!(result, Err(ConfigError::Missing("SUPABASE_URL"))));
    }

    #[test]
    fn rejects_empty_supabase_url() {
        let result = config_from(&[
            ("DATABASE_URL", "postgres://localhost/gacha"),
            ("SUPABASE_URL", " "),
        ]);
        assert!(matches!(result, Err(ConfigError::Empty("SUPABASE_URL"))));
    }

    #[test]
    fn rejects_supabase_urls_that_are_not_plain_https_origins() {
        for value in [
            "bhhhsgdsupmpdefcvuva.supabase.co",
            "http://bhhhsgdsupmpdefcvuva.supabase.co",
            "https://bhhhsgdsupmpdefcvuva.supabase.co/auth/v1",
            "https://bhhhsgdsupmpdefcvuva.supabase.co/?redirect=evil",
            "https://user:pass@bhhhsgdsupmpdefcvuva.supabase.co",
        ] {
            let result = config_from(&[
                ("DATABASE_URL", "postgres://localhost/gacha"),
                ("SUPABASE_URL", value),
            ]);
            assert!(
                matches!(result, Err(ConfigError::InvalidUrl("SUPABASE_URL"))),
                "{value} should be rejected"
            );
        }
    }

    #[test]
    fn keeps_a_non_default_port() {
        let config = config_from(&[
            ("DATABASE_URL", "postgres://localhost/gacha"),
            ("SUPABASE_URL", "https://example.com:8443"),
        ])
        .unwrap();
        assert_eq!(config.supabase_url(), "https://example.com:8443");
    }

    #[test]
    fn normalizes_supabase_url() {
        for value in [
            "https://bhhhsgdsupmpdefcvuva.supabase.co/",
            "https://bhhhsgdsupmpdefcvuva.supabase.co:443",
            "HTTPS://BHHHSGDSUPMPDEFCVUVA.SUPABASE.CO",
            "  https://bhhhsgdsupmpdefcvuva.supabase.co  ",
        ] {
            let config = config_from(&[
                ("DATABASE_URL", "postgres://localhost/gacha"),
                ("SUPABASE_URL", value),
            ])
            .unwrap();
            assert_eq!(config.supabase_url(), BASE_URL);
        }
    }
}
