//! Runtime configuration read from the process environment.

use std::env::{self, VarError};
use std::error::Error;
use std::fmt;
use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::num::ParseIntError;

const PORT_ENV: &str = "PORT";
const DEFAULT_BIND_ADDR: SocketAddr = SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 8080);

/// Server configuration.
#[derive(Debug)]
pub struct Config {
    pub bind_addr: SocketAddr,
}

impl Config {
    pub fn from_env() -> Result<Self, ConfigError> {
        Self::from_lookup(|key| env::var(key))
    }

    /// Builds the configuration from `lookup`. A `PORT` value binds the
    /// wildcard address, as containers require; without it the server listens
    /// on [`DEFAULT_BIND_ADDR`] for local runs.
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
        Ok(Self { bind_addr })
    }
}

/// Configuration failure.
#[derive(Debug)]
pub enum ConfigError {
    NotUnicode(&'static str),
    InvalidPort(ParseIntError),
    ZeroPort,
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::NotUnicode(name) => write!(f, "{name} is not valid unicode"),
            Self::InvalidPort(err) => write!(f, "invalid {PORT_ENV}: {err}"),
            Self::ZeroPort => write!(f, "{PORT_ENV} must be between 1 and 65535"),
        }
    }
}

impl Error for ConfigError {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        match self {
            Self::NotUnicode(_) | Self::ZeroPort => None,
            Self::InvalidPort(err) => Some(err),
        }
    }
}

#[cfg(test)]
mod tests {
    use std::ffi::OsString;

    use super::*;

    fn config_from(value: Option<&str>) -> Result<Config, ConfigError> {
        Config::from_lookup(|key| {
            assert_eq!(key, "PORT");
            match value {
                Some(value) => Ok(value.to_owned()),
                None => Err(VarError::NotPresent),
            }
        })
    }

    #[test]
    fn defaults_when_unset() {
        let config = config_from(None).unwrap();
        assert_eq!(config.bind_addr, SocketAddr::from(([127, 0, 0, 1], 8080)));
    }

    #[test]
    fn binds_wildcard_when_port_is_set() {
        let config = config_from(Some("9000")).unwrap();
        assert_eq!(config.bind_addr, SocketAddr::from(([0, 0, 0, 0], 9000)));
    }

    #[test]
    fn rejects_non_numeric_port() {
        assert!(matches!(
            config_from(Some("not-a-port")),
            Err(ConfigError::InvalidPort(_))
        ));
    }

    #[test]
    fn rejects_zero_port() {
        assert!(matches!(config_from(Some("0")), Err(ConfigError::ZeroPort)));
    }

    #[test]
    fn rejects_non_unicode_value() {
        let result = Config::from_lookup(|_| Err(VarError::NotUnicode(OsString::from("x"))));
        assert!(matches!(result, Err(ConfigError::NotUnicode(_))));
    }
}
