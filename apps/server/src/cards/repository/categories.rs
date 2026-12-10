//! SQL for the category operations.

use sqlx::Postgres;
use sqlx::Transaction;
use sqlx::postgres::PgPool;
use uuid::Uuid;

use super::with_timeout;
use crate::cards::error::CardsError;
use crate::cards::model::{CategoryName, DEFAULT_CATEGORY};

/// Returns the stored spelling of `name`, matching without regard to case.
///
/// Names are unique per user under `lower(name)`, so a lookup that ignores case
/// always finds the one row the caller means, and callers can use the returned
/// spelling to match cards.
pub(super) async fn resolve(
    executor: impl sqlx::Executor<'_, Database = Postgres>,
    user: Uuid,
    name: &str,
) -> Result<Option<String>, sqlx::Error> {
    sqlx::query_scalar("select name from categories where user_id = $1 and lower(name) = lower($2)")
        .bind(user)
        .bind(name)
        .fetch_optional(executor)
        .await
}

/// Lists the categories of `user`, the default category first.
pub(crate) async fn list_categories(pool: &PgPool, user: Uuid) -> Result<Vec<String>, CardsError> {
    let names: Vec<String> = with_timeout(
        sqlx::query_scalar("select name from categories where user_id = $1 order by name")
            .bind(user)
            .fetch_all(pool),
    )
    .await?;

    let mut categories = Vec::with_capacity(names.len() + 1);
    categories.push(DEFAULT_CATEGORY.to_owned());
    // The default category always exists in the table, so omit its stored row.
    categories.extend(
        names
            .into_iter()
            .filter(|name| !name.eq_ignore_ascii_case(DEFAULT_CATEGORY)),
    );
    Ok(categories)
}

/// Creates a category of `user` and returns its normalized name.
pub(crate) async fn create_category(
    pool: &PgPool,
    user: Uuid,
    name: CategoryName,
) -> Result<String, CardsError> {
    if name.is_default() {
        return Err(CardsError::Conflict);
    }
    let mut tx = crate::db::begin(pool)
        .await
        .map_err(CardsError::from_sqlx)?;
    sqlx::query("insert into categories (user_id, name) values ($1, $2)")
        .bind(user)
        .bind(name.as_str())
        .execute(&mut *tx)
        .await
        .map_err(CardsError::from_sqlx)?;
    tx.commit().await.map_err(CardsError::from_sqlx)?;
    Ok(name.as_str().to_owned())
}

/// Renames a category of `user`, carrying its cards along, and returns the new
/// name.
pub(crate) async fn rename_category(
    pool: &PgPool,
    user: Uuid,
    from: CategoryName,
    to: CategoryName,
) -> Result<String, CardsError> {
    if from.is_default() || to.is_default() {
        return Err(CardsError::Conflict);
    }
    let mut tx = crate::db::begin(pool)
        .await
        .map_err(CardsError::from_sqlx)?;
    let result = sqlx::query(
        "update categories set name = $3
         where user_id = $1 and lower(name) = lower($2)",
    )
    .bind(user)
    .bind(from.as_str())
    .bind(to.as_str())
    .execute(&mut *tx)
    .await
    .map_err(CardsError::from_sqlx)?;
    if result.rows_affected() == 0 {
        return Err(CardsError::NotFound);
    }
    tx.commit().await.map_err(CardsError::from_sqlx)?;
    Ok(to.as_str().to_owned())
}

/// Deletes a category of `user` together with its cards.
pub(crate) async fn delete_category(
    pool: &PgPool,
    user: Uuid,
    name: CategoryName,
) -> Result<(), CardsError> {
    if name.is_default() {
        return Err(CardsError::Conflict);
    }
    let mut tx = crate::db::begin(pool)
        .await
        .map_err(CardsError::from_sqlx)?;
    let result = sqlx::query(
        "delete from categories
         where user_id = $1 and lower(name) = lower($2)",
    )
    .bind(user)
    .bind(name.as_str())
    .execute(&mut *tx)
    .await
    .map_err(CardsError::from_sqlx)?;
    if result.rows_affected() == 0 {
        return Err(CardsError::NotFound);
    }
    tx.commit().await.map_err(CardsError::from_sqlx)?;
    Ok(())
}

/// Resolves the category a write targets, creating the default row or checking
/// that an explicit one exists. Returns the name to store.
pub(super) async fn resolve_for_write(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    category: Option<CategoryName>,
) -> Result<String, CardsError> {
    match category {
        Some(category) if !category.is_default() => resolve(&mut **tx, user, category.as_str())
            .await
            .map_err(CardsError::from_sqlx)?
            .ok_or(CardsError::NotFound),
        _ => {
            ensure_default_category(tx, user).await?;
            Ok(DEFAULT_CATEGORY.to_owned())
        }
    }
}

/// Inserts the default category row when it does not exist yet.
pub(super) async fn ensure_default_category(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
) -> Result<(), CardsError> {
    sqlx::query(
        "insert into categories (user_id, name) values ($1, $2)
         on conflict do nothing",
    )
    .bind(user)
    .bind(DEFAULT_CATEGORY)
    .execute(&mut **tx)
    .await
    .map_err(CardsError::from_sqlx)?;
    Ok(())
}
