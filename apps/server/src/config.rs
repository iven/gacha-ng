//! Runtime configuration read from the process environment.

use std::env::{self, VarError};
use std::error::Error;
use std::fmt;
use std::net::{AddrParseError, SocketAddr};

const BIND_ADDR_ENV: &str = "GACHA_BIND_ADDR";
const DEFAULT_BIND_ADDR: &str = "127.0.0.1:8080";

/// Server configuration.
#[derive(Debug)]
pub struct Config {
    pub bind_addr: SocketAddr,
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        Self::from_lookup(|key| env::var(key))
    }

    /// Builds the configuration from `lookup`, falling back to
    /// [`DEFAULT_BIND_ADDR`] when the variable is absent.
    fn from_lookup(lookup: impl Fn(&str) -> Result<String, VarError>) -> Result<Self, ConfigError> {
        let raw = match lookup(BIND_ADDR_ENV) {
            Ok(raw) => raw,
            Err(VarError::NotPresent) => DEFAULT_BIND_ADDR.to_owned(),
            Err(VarError::NotUnicode(_)) => return Err(ConfigError::NotUnicode(BIND_ADDR_ENV)),
        };
        Ok(Self {
            bind_addr: raw.parse().map_err(ConfigError::InvalidAddr)?,
        })
    }
}

/// Configuration failure.
#[derive(Debug)]
pub enum ConfigError {
    NotUnicode(&'static str),
    InvalidAddr(AddrParseError),
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::NotUnicode(name) => write!(f, "{name} is not valid unicode"),
            Self::InvalidAddr(err) => write!(f, "invalid bind address: {err}"),
        }
    }
}

impl Error for ConfigError {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        match self {
            Self::NotUnicode(_) => None,
            Self::InvalidAddr(err) => Some(err),
        }
    }
}

#[cfg(test)]
mod tests {
    use std::ffi::OsString;

    use super::*;

    fn config_from(value: Option<&str>) -> Result<Config, ConfigError> {
        Config::from_lookup(|key| {
            assert_eq!(key, "GACHA_BIND_ADDR");
            match value {
                Some(value) => Ok(value.to_owned()),
                None => Err(VarError::NotPresent),
            }
        })
    }

    #[test]
    fn defaults_when_unset() {
        let config = config_from(None).unwrap();
        assert_eq!(config.bind_addr, DEFAULT_BIND_ADDR.parse().unwrap());
    }

    #[test]
    fn uses_value_when_set() {
        let config = config_from(Some("0.0.0.0:9000")).unwrap();
        assert_eq!(config.bind_addr, "0.0.0.0:9000".parse().unwrap());
    }

    #[test]
    fn rejects_invalid_value() {
        assert!(matches!(
            config_from(Some("not-an-address")),
            Err(ConfigError::InvalidAddr(_))
        ));
    }

    #[test]
    fn rejects_non_unicode_value() {
        let result = Config::from_lookup(|_| Err(VarError::NotUnicode(OsString::from("x"))));
        assert!(matches!(result, Err(ConfigError::NotUnicode(_))));
    }
}
