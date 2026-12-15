//! Per-user request rate limiting backed by Postgres.
//!
//! `check` returns `sqlx::Error` directly: the only failure is the database
//! being unavailable, which `http` maps to `503`.

use sqlx::PgPool;
use uuid::Uuid;

/// Write requests a user may send in one window.
const WRITE_LIMIT_PER_MINUTE: i32 = 30;

/// Cards a user may page through in one window.
///
/// Reporting a card as seen costs one request per card, and a user moving
/// through the queue faster than four cards a second is not reading them.
const SEEN_LIMIT_PER_MINUTE: i32 = 240;

/// A counter of `rate_limits`, one fixed one-minute window each.
///
/// The two buckets share the user's row, and therefore its lock, but not the
/// counter: a user paging through the queue cannot use up the write budget.
pub(crate) trait Bucket: Copy + Default {
    /// Requests of this bucket a user may send in one window.
    fn limit(self) -> i32;

    /// The upsert counting one request of this bucket.
    fn count_sql(self) -> &'static str;
}

/// Requests that write a card, a category or a review.
#[derive(Clone, Copy, Default)]
pub(crate) struct Write;

impl Bucket for Write {
    fn limit(self) -> i32 {
        WRITE_LIMIT_PER_MINUTE
    }

    fn count_sql(self) -> &'static str {
        WRITE_SQL
    }
}

/// Requests that report a card as seen.
#[derive(Clone, Copy, Default)]
pub(crate) struct Seen;

impl Bucket for Seen {
    fn limit(self) -> i32 {
        SEEN_LIMIT_PER_MINUTE
    }

    fn count_sql(self) -> &'static str {
        SEEN_SQL
    }
}

/// Counts requests in the fixed one-minute windows of `rate_limits` and reports
/// when a user has used up a bucket's limit.
#[derive(Clone)]
pub(crate) struct RateLimit {
    pool: PgPool,
}

impl RateLimit {
    pub(crate) fn new(pool: PgPool) -> Self {
        Self { pool }
    }

    /// Counts one request of `bucket` by `user` and returns how many seconds to
    /// wait when the user is over that bucket's limit.
    pub(crate) async fn check<B: Bucket>(
        &self,
        user: Uuid,
        bucket: B,
    ) -> Result<Option<u64>, sqlx::Error> {
        let mut tx = crate::db::begin(&self.pool).await?;
        // The user's row is locked by the upsert, so concurrent requests
        // serialize and the counter never loses an increment.
        let (count, retry_after): (i32, i64) = sqlx::query_as(bucket.count_sql())
            .bind(user)
            .fetch_one(&mut *tx)
            .await?;
        tx.commit().await?;
        Ok((count > bucket.limit()).then_some(retry_after as u64))
    }
}

const WRITE_SQL: &str = "insert into rate_limits (user_id, window_start, count)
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
         ))::bigint";

// The insert supplies the write window too: its columns have no defaults, and a
// user whose first request is a "seen" opens the write window with zero writes
// in it.
// The two statements repeat the window check and the Retry-After expression on
// purpose: buckets stay const SQL instead of column names formatted at runtime,
// so the statement sent is the statement written here.
const SEEN_SQL: &str =
    "insert into rate_limits (user_id, window_start, count, seen_window_start, seen_count)
     values ($1, date_trunc('minute', now()), 0, date_trunc('minute', now()), 1)
     on conflict (user_id) do update set
         seen_count = case
             when rate_limits.seen_window_start = date_trunc('minute', now())
             then rate_limits.seen_count + 1
             else 1
         end,
         seen_window_start = date_trunc('minute', now())
     returning seen_count,
         ceil(extract(epoch from
             date_trunc('minute', now()) + interval '1 minute' - now()
         ))::bigint";
