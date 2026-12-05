//! SQL for the card operations.

use sqlx::postgres::PgPool;
use sqlx::{Postgres, Transaction};
use uuid::Uuid;

use super::{CardPageRow, CardRow, with_timeout};
use crate::cards::error::CardsError;
use crate::cards::model::{CategoryName, DEFAULT_CATEGORY, ListCards};
use crate::cards::view::{CardPage, CardView};

/// Inserts a card, creating the default category row when needed.
pub(crate) async fn create(
    pool: &PgPool,
    user: Uuid,
    body: String,
    category: Option<CategoryName>,
) -> Result<CardView, CardsError> {
    let mut tx = crate::db::begin(pool)
        .await
        .map_err(CardsError::from_sqlx)?;
    let category = resolve_for_write(&mut tx, user, category).await?;

    let row = sqlx::query_as::<_, CardRow>(
        "insert into cards (id, user_id, body, category)
         values ($1, $2, $3, $4)
         returning id, body, category, updated_at",
    )
    .bind(Uuid::now_v7())
    .bind(user)
    .bind(body)
    .bind(&category)
    .fetch_one(&mut *tx)
    .await
    .map_err(CardsError::from_sqlx)?;

    tx.commit().await.map_err(CardsError::from_sqlx)?;
    Ok(row.into())
}

/// Returns one card of `user`.
pub(crate) async fn get(pool: &PgPool, user: Uuid, id: Uuid) -> Result<CardView, CardsError> {
    let row = with_timeout(
        sqlx::query_as::<_, CardRow>(
            "select id, body, category, updated_at
             from cards
             where user_id = $1 and id = $2",
        )
        .bind(user)
        .bind(id)
        .fetch_optional(pool),
    )
    .await?
    .ok_or(CardsError::NotFound)?;
    Ok(row.into())
}

/// Lists one page of cards of `user`, with the number of matching cards.
pub(crate) async fn list(
    pool: &PgPool,
    user: Uuid,
    list: ListCards,
) -> Result<CardPage, CardsError> {
    // Cards store the category spelling as it was created, so resolve the
    // filter to that spelling before matching; an unknown category matches
    // nothing.
    let category = match list.category.as_ref() {
        Some(category) => {
            match with_timeout(super::categories::resolve(pool, user, category.as_str())).await? {
                Some(name) => Some(name),
                None => {
                    return Ok(CardPage {
                        items: Vec::new(),
                        total: 0,
                    });
                }
            }
        }
        None => None,
    };
    let rows = with_timeout(
        sqlx::query_as::<_, CardPageRow>(
            "select c.id, c.body, c.category, c.updated_at, t.total
             from (
                 select count(*) as total
                 from cards
                 where user_id = $1 and ($2::text is null or category = $2)
             ) t
             left join lateral (
                 select id, body, category, updated_at
                 from cards
                 where user_id = $1 and ($2::text is null or category = $2)
                 order by updated_at desc, id desc
                 limit $3 offset $4
             ) c on true
             order by c.updated_at desc, c.id desc",
        )
        .bind(user)
        .bind(category)
        .bind(list.limit)
        .bind(list.offset)
        .fetch_all(pool),
    )
    .await?;

    let total = rows.first().map_or(0, |row| row.total);
    let items = rows
        .into_iter()
        .filter_map(
            |row| match (row.id, row.body, row.category, row.updated_at) {
                (Some(id), Some(body), Some(category), Some(updated_at)) => Some(CardView {
                    id,
                    body,
                    category,
                    updated_at,
                }),
                _ => None,
            },
        )
        .collect();
    Ok(CardPage { items, total })
}

/// Updates the content or category of a card. Returns the unchanged card
/// without bumping `updated_at` when the request changes nothing.
pub(crate) async fn update(
    pool: &PgPool,
    user: Uuid,
    id: Uuid,
    body: Option<String>,
    category: Option<CategoryName>,
) -> Result<CardView, CardsError> {
    let mut tx = crate::db::begin(pool)
        .await
        .map_err(CardsError::from_sqlx)?;

    let current = sqlx::query_as::<_, CardRow>(
        "select id, body, category, updated_at
         from cards
         where user_id = $1 and id = $2
         for update",
    )
    .bind(user)
    .bind(id)
    .fetch_optional(&mut *tx)
    .await
    .map_err(CardsError::from_sqlx)?
    .ok_or(CardsError::NotFound)?;

    let new_body = body.unwrap_or_else(|| current.body.clone());
    let new_category = match category {
        Some(category) => resolve_for_write(&mut tx, user, Some(category)).await?,
        None => current.category.clone(),
    };

    if new_body == current.body && new_category == current.category {
        tx.commit().await.map_err(CardsError::from_sqlx)?;
        return Ok(current.into());
    }

    let row = sqlx::query_as::<_, CardRow>(
        "update cards
         set body = $3, category = $4, updated_at = now()
         where user_id = $1 and id = $2
         returning id, body, category, updated_at",
    )
    .bind(user)
    .bind(id)
    .bind(new_body)
    .bind(new_category)
    .fetch_one(&mut *tx)
    .await
    .map_err(CardsError::from_sqlx)?;

    tx.commit().await.map_err(CardsError::from_sqlx)?;
    Ok(row.into())
}

/// Deletes a card of `user`.
pub(crate) async fn delete(pool: &PgPool, user: Uuid, id: Uuid) -> Result<(), CardsError> {
    let mut tx = crate::db::begin(pool)
        .await
        .map_err(CardsError::from_sqlx)?;
    let result = sqlx::query("delete from cards where user_id = $1 and id = $2")
        .bind(user)
        .bind(id)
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
async fn resolve_for_write(
    tx: &mut Transaction<'_, Postgres>,
    user: Uuid,
    category: Option<CategoryName>,
) -> Result<String, CardsError> {
    match category {
        Some(category) if !category.is_default() => {
            super::categories::resolve(&mut **tx, user, category.as_str())
                .await
                .map_err(CardsError::from_sqlx)?
                .ok_or(CardsError::NotFound)
        }
        _ => {
            ensure_default_category(tx, user).await?;
            Ok(DEFAULT_CATEGORY.to_owned())
        }
    }
}

/// Inserts the default category row when it does not exist yet.
async fn ensure_default_category(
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
