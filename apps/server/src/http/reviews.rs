//! Collection endpoints of reviews.

use axum::Json;
use axum::extract::State;
use serde::Deserialize;
use utoipa::IntoParams;

use crate::AppState;
use crate::cards::ListQueue;
use crate::cards::ReviewQueue;
use crate::error::AppError;
use crate::http::extract::{AuthUser, QueryArgs};

/// Query parameters of `GET /reviews/queue`.
///
/// `limit` stays a string so a non-numeric value becomes the same 422 as an
/// out-of-range one.
#[derive(Deserialize, IntoParams)]
#[into_params(parameter_in = Query)]
pub(crate) struct ReviewQueueQuery {
    /// Page size, between 1 and 200; defaults to 100.
    #[param(value_type = Option<i64>)]
    limit: Option<String>,
}

#[utoipa::path(
    get,
    path = "/reviews/queue",
    security(("bearer_auth" = [])),
    params(ReviewQueueQuery),
    responses(
        (status = 200, body = ReviewQueue),
        (status = 401, description = "Missing or invalid access token"),
        (status = 422, description = "Invalid limit"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn review_queue(
    State(state): State<AppState>,
    auth: AuthUser,
    QueryArgs(query): QueryArgs<ReviewQueueQuery>,
) -> Result<Json<ReviewQueue>, AppError> {
    let list = ListQueue::new(query.limit.as_deref())?;
    Ok(Json(state.cards().queue(auth.user_id, list).await?))
}
