//! Cards and their categories: the bounded context's public face.

mod error;
mod model;
mod repository;
mod scheduler;
mod view;

pub(crate) use error::CardsError;
#[cfg(test)]
pub(crate) use model::MAX_BODY_CHARS;
pub(crate) use model::{CardBody, CategoryName, ListCards};
pub(crate) use view::{CardPage, CardView};

use sqlx::PgPool;
use uuid::Uuid;

/// Entry point of the cards bounded context. It owns the pool shared with the
/// rest of the server and carries both card and category operations.
#[derive(Clone)]
pub(crate) struct Cards {
    pool: PgPool,
}

impl Cards {
    pub(crate) fn new(pool: PgPool) -> Self {
        Self { pool }
    }

    pub(crate) async fn create(
        &self,
        user: Uuid,
        body: CardBody,
        category: Option<CategoryName>,
    ) -> Result<CardView, CardsError> {
        repository::create(&self.pool, user, body.into_string(), category).await
    }

    pub(crate) async fn get(&self, user: Uuid, id: Uuid) -> Result<CardView, CardsError> {
        repository::get(&self.pool, user, id).await
    }

    pub(crate) async fn list(&self, user: Uuid, list: ListCards) -> Result<CardPage, CardsError> {
        repository::list(&self.pool, user, list).await
    }

    pub(crate) async fn update(
        &self,
        user: Uuid,
        id: Uuid,
        body: Option<CardBody>,
        category: Option<CategoryName>,
    ) -> Result<CardView, CardsError> {
        repository::update(
            &self.pool,
            user,
            id,
            body.map(CardBody::into_string),
            category,
        )
        .await
    }

    pub(crate) async fn delete(&self, user: Uuid, id: Uuid) -> Result<(), CardsError> {
        repository::delete(&self.pool, user, id).await
    }

    pub(crate) async fn list_categories(&self, user: Uuid) -> Result<Vec<String>, CardsError> {
        repository::list_categories(&self.pool, user).await
    }

    pub(crate) async fn create_category(
        &self,
        user: Uuid,
        name: CategoryName,
    ) -> Result<String, CardsError> {
        repository::create_category(&self.pool, user, name).await
    }

    pub(crate) async fn rename_category(
        &self,
        user: Uuid,
        from: CategoryName,
        to: CategoryName,
    ) -> Result<String, CardsError> {
        repository::rename_category(&self.pool, user, from, to).await
    }

    pub(crate) async fn delete_category(
        &self,
        user: Uuid,
        name: CategoryName,
    ) -> Result<(), CardsError> {
        repository::delete_category(&self.pool, user, name).await
    }
}
