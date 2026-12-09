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
