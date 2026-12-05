//! Per-user write rate limiting backed by Postgres.
//!
//! `check` returns `sqlx::Error` directly: the only failure is the database
//! being unavailable, which `http` maps to `503`.

use sqlx::PgPool;
use uuid::Uuid;

/// Write requests a user may send in one window.
const WRITE_LIMIT_PER_MINUTE: i32 = 30;

/// Counts write requests in a fixed one-minute window and reports when a user
/// has used up the limit.
#[derive(Clone)]
pub(crate) struct RateLimit {
    pool: PgPool,
}

impl RateLimit {
    pub(crate) fn new(pool: PgPool) -> Self {
        Self { pool }
    }

    /// Counts one write request of `user` and returns how many seconds to wait
    /// when the user is over the limit.
    pub(crate) async fn check(&self, user: Uuid) -> Result<Option<u64>, sqlx::Error> {
        let mut tx = crate::db::begin(&self.pool).await?;
        // The user's row is locked by the upsert, so concurrent writes
        // serialize and the counter never loses an increment.
        let (count, retry_after): (i32, i64) = sqlx::query_as(
            "insert into rate_limits (user_id, window_start, count)
             values ($1, date_trunc('minute', now()), 1)
             on conflict (user_id) do update set
                 count = case
                     when rate_limits.window_start = date_trunc('minute', now())
                     then rate_limits.count + 1
                     else 1
                 end,
                 window_start = date_trunc('minute', now())
             returning count,
                 ceil(extract(epoch from
                     date_trunc('minute', now()) + interval '1 minute' - now()
                 ))::bigint",
        )
        .bind(user)
        .fetch_one(&mut *tx)
        .await?;
        tx.commit().await?;
        Ok((count > WRITE_LIMIT_PER_MINUTE).then_some(retry_after as u64))
    }
}
