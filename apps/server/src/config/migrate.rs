//! Migration configuration.

use std::env::{self, VarError};

use super::{ConfigError, required};

const MIGRATE_DATABASE_URL_ENV: &str = "MIGRATE_DATABASE_URL";

/// Configuration for the migration binary.
pub struct MigrateConfig {
    database_url: String,
}

impl MigrateConfig {
    pub fn from_env() -> Result<Self, ConfigError> {
        Self::from_lookup(|key| env::var(key))
    }

    fn from_lookup(lookup: impl Fn(&str) -> Result<String, VarError>) -> Result<Self, ConfigError> {
        Ok(Self {
            database_url: required(&lookup, MIGRATE_DATABASE_URL_ENV)?,
        })
    }

    /// Postgres connection string used for migrations.
    pub fn database_url(&self) -> &str {
        &self.database_url
    }
}

#[cfg(test)]
mod tests {
    use super::super::test_support::{lookup, vars};
    use super::*;

    #[test]
    fn requires_its_own_url() {
        let result = MigrateConfig::from_lookup(lookup(&vars(&[(
            "DATABASE_URL",
            "postgres://localhost/gacha",
        )])));
        assert!(matches!(
            result,
            Err(ConfigError::Missing("MIGRATE_DATABASE_URL"))
        ));
    }

    #[test]
    fn reads_its_url() {
        let result = MigrateConfig::from_lookup(lookup(&vars(&[(
            "MIGRATE_DATABASE_URL",
            "postgres://localhost/gacha",
        )])));
        let config = result.unwrap();
        assert_eq!(config.database_url(), "postgres://localhost/gacha");
    }
}
