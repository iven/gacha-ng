#![cfg(feature = "db-tests")]

//! Invariants the migrations must keep once they are applied.
//!
//! These read the catalog rather than exercising access: the `anon` and
//! `authenticated` roles exist only on Supabase, and creating them from
//! parallel `#[sqlx::test]` databases would race on cluster-wide objects, so
//! the grant revocation has no local counterpart to assert.

use sqlx::PgPool;

/// Tables that must exist once the migrations have run. A floor, not the full
/// set: adding a table does not need an entry here, and the list only proves the
/// migrations ran. `_sqlx_migrations` comes from sqlx rather than from them.
const REQUIRED_TABLES: [&str; 5] = [
    "_sqlx_migrations",
    "card_reviews",
    "cards",
    "categories",
    "rate_limits",
];

/// The public schema is exposed through PostgREST, where `anon` and
/// `authenticated` can reach every table. A table without row level security is
/// therefore readable and writable by anyone holding the project's anon key, so
/// every table must enable it.
#[sqlx::test(migrations = "./migrations")]
async fn migrations_leave_no_public_table_exposed_to_postgrest(pool: PgPool) {
    let tables: Vec<(String, bool)> = sqlx::query_as(
        "select tablename, rowsecurity
           from pg_tables
          where schemaname = 'public'
          order by tablename",
    )
    .fetch_all(&pool)
    .await
    .expect("read the catalog");

    let missing: Vec<&str> = REQUIRED_TABLES
        .iter()
        .copied()
        .filter(|required| !tables.iter().any(|(table, _)| table == required))
        .collect();

    assert!(
        missing.is_empty(),
        "the migrations did not create these tables: {missing:?}"
    );

    let unprotected: Vec<&str> = tables
        .iter()
        .filter(|(_, rowsecurity)| !rowsecurity)
        .map(|(table, _)| table.as_str())
        .collect();

    assert!(
        unprotected.is_empty(),
        "these public tables are reachable through PostgREST: {unprotected:?}"
    );
}

/// The seen bucket lives on the existing counter row: `rate_limits` gains the
/// columns instead of a second table.
#[sqlx::test(migrations = "./migrations")]
async fn rate_limits_carries_the_seen_bucket_columns(pool: PgPool) {
    let columns: Vec<String> = sqlx::query_scalar(
        "select column_name
           from information_schema.columns
          where table_schema = 'public' and table_name = 'rate_limits'
          order by column_name",
    )
    .fetch_all(&pool)
    .await
    .expect("read the catalog");

    for required in ["seen_count", "seen_window_start"] {
        assert!(
            columns.iter().any(|column| column == required),
            "{required} is missing from rate_limits: {columns:?}"
        );
    }
}

/// The queue reads a page that is not full from this index's order, so its
/// columns must stay the order the fallback query asks for.
#[sqlx::test(migrations = "./migrations")]
async fn the_queue_fallback_index_matches_its_order(pool: PgPool) {
    let definition: String = sqlx::query_scalar(
        "select indexdef
           from pg_indexes
          where schemaname = 'public' and indexname = 'cards_user_last_seen_idx'",
    )
    .fetch_one(&pool)
    .await
    .expect("read the catalog");

    assert!(
        definition.contains("(user_id, COALESCE(last_seen, created_at), id)"),
        "unexpected definition: {definition}"
    );
}

/// The upsert of the version deployed before 0005 keeps working while both
/// versions serve traffic: it must not be broken by the new columns.
#[sqlx::test(migrations = "./migrations")]
async fn the_old_write_upsert_still_applies(pool: PgPool) {
    let user = uuid::Uuid::now_v7();
    // One transaction keeps `now()` constant, so a minute boundary cannot reset
    // the counter between the two runs.
    let mut tx = pool.begin().await.expect("start a transaction");
    for _ in 0..2 {
        sqlx::query(
            "insert into rate_limits (user_id, window_start, count)
             values ($1, date_trunc('minute', now()), 1)
             on conflict (user_id) do update set
                 count = case
                     when rate_limits.window_start = date_trunc('minute', now())
                     then rate_limits.count + 1
                     else 1
                 end,
                 window_start = date_trunc('minute', now())",
        )
        .bind(user)
        .execute(&mut *tx)
        .await
        .expect("the pre-0005 upsert still applies");
    }
    let count: i32 = sqlx::query_scalar("select count from rate_limits where user_id = $1")
        .bind(user)
        .fetch_one(&mut *tx)
        .await
        .expect("read the counter");
    tx.rollback().await.expect("roll back");
    assert_eq!(count, 2);
}
