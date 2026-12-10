//! Cards and their categories: the bounded context's public face.

mod error;
mod model;
mod queue;
mod repository;
mod reviews;
mod scheduler;
mod view;

pub(crate) use error::CardsError;
#[cfg(test)]
pub(crate) use model::MAX_BODY_CHARS;
pub(crate) use model::{CardBody, CategoryName, ListCards, ListQueue, ReviewSubmission};
pub(crate) use view::{CardPage, CardView, ReviewQueue, ScheduledCard};

use std::sync::Arc;

use sqlx::PgPool;
use uuid::Uuid;

use scheduler::Scheduler;

/// Entry point of the cards bounded context. It owns the pool shared with the
/// rest of the server and carries both card and category operations.
#[derive(Clone)]
pub(crate) struct Cards {
    pool: PgPool,
    scheduler: Arc<Scheduler>,
}

impl Cards {
    pub(crate) fn new(pool: PgPool) -> Self {
        Self {
            pool,
            scheduler: Arc::new(Scheduler::new()),
        }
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

    /// Returns the cards to review now, ordered by the scheduler.
    pub(crate) async fn queue(
        &self,
        user: Uuid,
        list: ListQueue,
    ) -> Result<ReviewQueue, CardsError> {
        reviews::queue(&self.pool, &self.scheduler, user, list).await
    }

    /// Records that the user moved past a card ("next card").
    pub(crate) async fn seen(&self, user: Uuid, id: Uuid) -> Result<(), CardsError> {
        reviews::seen(&self.pool, user, id).await
    }

    /// Records a review of a card and reschedules it.
    pub(crate) async fn review(
        &self,
        user: Uuid,
        id: Uuid,
        submission: ReviewSubmission,
    ) -> Result<(ScheduledCard, bool), CardsError> {
        reviews::review(&self.pool, &self.scheduler, user, id, submission).await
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
