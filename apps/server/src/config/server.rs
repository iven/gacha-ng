//! Server configuration.

use std::env::{self, VarError};
use std::net::{IpAddr, Ipv4Addr, SocketAddr};

use super::{ConfigError, PORT_ENV, required};

const DATABASE_URL_ENV: &str = "DATABASE_URL";
const DEFAULT_BIND_ADDR: SocketAddr = SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 8080);

/// Server configuration.
pub struct Config {
    pub bind_addr: SocketAddr,
    database_url: String,
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        Self::from_lookup(|key| env::var(key))
    }

    /// Builds the configuration from `lookup`. A `PORT` value binds the
    /// wildcard address, as containers require; without it the server listens
    /// on [`DEFAULT_BIND_ADDR`] for local runs. `DATABASE_URL` is required.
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
        Ok(Self {
            bind_addr,
            database_url,
        })
    }

    /// Postgres connection string used by the application.
    pub(crate) fn database_url(&self) -> &str {
        &self.database_url
    }
}

#[cfg(test)]
mod tests {
    use std::env::VarError;
    use std::ffi::OsString;

    use super::super::test_support::{lookup, vars};
    use super::*;

    fn config_from(pairs: &[(&str, &str)]) -> Result<Config, ConfigError> {
        Config::from_lookup(lookup(&vars(pairs)))
    }

    #[test]
    fn defaults_when_port_is_unset() {
        let config = config_from(&[("DATABASE_URL", "postgres://localhost/gacha")]).unwrap();
        assert_eq!(config.bind_addr, SocketAddr::from(([127, 0, 0, 1], 8080)));
    }

    #[test]
    fn binds_wildcard_when_port_is_set() {
        let config = config_from(&[
            ("PORT", "9000"),
            ("DATABASE_URL", "postgres://localhost/gacha"),
        ])
        .unwrap();
        assert_eq!(config.bind_addr, SocketAddr::from(([0, 0, 0, 0], 9000)));
    }

    #[test]
    fn rejects_non_numeric_port() {
        let result = config_from(&[
            ("PORT", "not-a-port"),
            ("DATABASE_URL", "postgres://localhost/gacha"),
        ]);
        assert!(matches!(result, Err(ConfigError::InvalidPort(_))));
    }

    #[test]
    fn rejects_zero_port() {
        let result = config_from(&[
            ("PORT", "0"),
            ("DATABASE_URL", "postgres://localhost/gacha"),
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
        let result = config_from(&[]);
        assert!(matches!(result, Err(ConfigError::Missing("DATABASE_URL"))));
    }

    #[test]
    fn rejects_empty_database_url() {
        let result = config_from(&[("DATABASE_URL", "  ")]);
        assert!(matches!(result, Err(ConfigError::Empty("DATABASE_URL"))));
    }

    #[test]
    fn rejects_non_unicode_database_url() {
        let result = Config::from_lookup(|key| {
            if key == "DATABASE_URL" {
                Err(VarError::NotUnicode(OsString::from("x")))
            } else {
                Err(VarError::NotPresent)
            }
        });
        assert!(matches!(
            result,
            Err(ConfigError::NotUnicode("DATABASE_URL"))
        ));
    }
}
