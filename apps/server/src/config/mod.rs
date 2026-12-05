//! Runtime configuration read from the process environment.

mod migrate;
mod server;

pub use migrate::MigrateConfig;
pub use server::Config;

use std::env::VarError;
use std::error::Error;
use std::fmt;
use std::num::ParseIntError;

const PORT_ENV: &str = "PORT";

fn required(
    lookup: &impl Fn(&str) -> Result<String, VarError>,
    name: &'static str,
) -> Result<String, ConfigError> {
    match lookup(name) {
        Ok(value) if value.trim().is_empty() => Err(ConfigError::Empty(name)),
        Ok(value) => Ok(value),
        Err(VarError::NotPresent) => Err(ConfigError::Missing(name)),
        Err(VarError::NotUnicode(_)) => Err(ConfigError::NotUnicode(name)),
    }
}

/// Configuration failure.
#[derive(Debug)]
pub enum ConfigError {
    NotUnicode(&'static str),
    Missing(&'static str),
    Empty(&'static str),
    InvalidPort(ParseIntError),
    ZeroPort,
    InvalidUrl(&'static str),
}

impl fmt::Display for ConfigError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::NotUnicode(name) => write!(f, "{name} is not valid unicode"),
            Self::Missing(name) => write!(f, "{name} must be set"),
            Self::Empty(name) => write!(f, "{name} must not be empty"),
            Self::InvalidPort(err) => write!(f, "invalid {PORT_ENV}: {err}"),
            Self::ZeroPort => write!(f, "{PORT_ENV} must be between 1 and 65535"),
            Self::InvalidUrl(name) => write!(
                f,
                "{name} must be an https origin without a path, query or credentials"
            ),
        }
    }
}

impl Error for ConfigError {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        match self {
            Self::InvalidPort(err) => Some(err),
            Self::NotUnicode(_)
            | Self::Missing(_)
            | Self::Empty(_)
            | Self::ZeroPort
            | Self::InvalidUrl(_) => None,
        }
    }
}

#[cfg(test)]
pub(super) mod test_support {
    use std::collections::HashMap;
    use std::env::VarError;

    pub(super) fn vars<'a>(pairs: &'a [(&'a str, &'a str)]) -> HashMap<&'a str, &'a str> {
        pairs.iter().copied().collect()
    }

    pub(super) fn lookup<'a>(
        vars: &'a HashMap<&'a str, &'a str>,
    ) -> impl Fn(&str) -> Result<String, VarError> + 'a {
        move |key| match vars.get(key) {
            Some(value) => Ok((*value).to_owned()),
            None => Err(VarError::NotPresent),
        }
    }
}
