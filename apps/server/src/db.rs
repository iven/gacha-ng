//! Postgres connections shared by the server and the migration binary.

use std::error::Error;
use std::fmt;
use std::str::FromStr;
use std::time::Duration;

use sqlx::postgres::{PgConnectOptions, PgPool, PgPoolOptions, PgSslMode};
use sqlx::{Postgres, Transaction};

/// Supabase root CA, added to the rustls trust store so `VerifyFull` can
/// validate the pooler. Public roots stay trusted as well.
const ROOT_CERT: &[u8] = include_bytes!("../certs/prod-ca-2021.crt");
const CONNECT_TIMEOUT: Duration = Duration::from_secs(5);
/// Connections this instance may open. The pooler sets its own `pool_size` on
/// the Supavisor side per compute; this is the per-instance budget, not a copy
/// of that number.
const POOL_MAX_CONNECTIONS: u32 = 10;
const POOL_ACQUIRE_TIMEOUT: Duration = Duration::from_secs(2);
const POOL_IDLE_TIMEOUT: Duration = Duration::from_secs(60);
const POOL_MAX_LIFETIME: Duration = Duration::from_secs(240);

/// Builds connection options with TLS verification and no statement cache.
///
/// The transaction pooler does not support prepared statements, so the cache
/// is disabled. Both the server and the migration binary use these options.
pub fn connect_options(url: &str) -> Result<PgConnectOptions, DbError> {
    PgConnectOptions::from_str(url)
        .map_err(DbError::Parse)
        .map(|options| {
            options
                .ssl_mode(PgSslMode::VerifyFull)
                .ssl_root_cert_from_pem(ROOT_CERT.to_vec())
                .statement_cache_capacity(0)
        })
}

/// Connects the shared pool and probes it once.
pub async fn connect(url: &str) -> Result<PgPool, DbError> {
    let options = connect_options(url)?;
    let pool = PgPoolOptions::new()
        .max_connections(POOL_MAX_CONNECTIONS)
        .min_connections(0)
        .acquire_timeout(POOL_ACQUIRE_TIMEOUT)
        .idle_timeout(POOL_IDLE_TIMEOUT)
        .max_lifetime(POOL_MAX_LIFETIME)
        .test_before_acquire(false)
        .connect_with(options)
        .await
        .map_err(DbError::Connect)?;

    tokio::time::timeout(CONNECT_TIMEOUT, sqlx::query("SELECT 1").execute(&pool))
        .await
        .map_err(|_| DbError::ProbeTimeout)?
        .map_err(DbError::Probe)?;

    Ok(pool)
}

/// Starts a transaction bounded by the statement and idle timeouts.
pub async fn begin(pool: &PgPool) -> Result<Transaction<'_, Postgres>, sqlx::Error> {
    let mut transaction = pool.begin().await?;
    sqlx::query("set local statement_timeout = '5s'")
        .execute(&mut *transaction)
        .await?;
    sqlx::query("set local idle_in_transaction_session_timeout = '10s'")
        .execute(&mut *transaction)
        .await?;
    Ok(transaction)
}

/// Database setup failure.
#[derive(Debug)]
pub enum DbError {
    Parse(sqlx::Error),
    Connect(sqlx::Error),
    Probe(sqlx::Error),
    ProbeTimeout,
}

impl fmt::Display for DbError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Parse(err) => write!(f, "invalid database url: {err}"),
            Self::Connect(err) => write!(f, "database connection failed: {err}"),
            Self::Probe(err) => write!(f, "database probe failed: {err}"),
            Self::ProbeTimeout => write!(f, "database probe timed out"),
        }
    }
}

impl Error for DbError {
    fn source(&self) -> Option<&(dyn Error + 'static)> {
        match self {
            Self::Parse(err) | Self::Connect(err) | Self::Probe(err) => Some(err),
            Self::ProbeTimeout => None,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rejects_unparseable_url() {
        assert!(matches!(
            connect_options("not a url"),
            Err(DbError::Parse(_))
        ));
    }
}
