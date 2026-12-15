//! Endpoints of a single card.

use axum::Json;
use axum::extract::State;
use axum::http::StatusCode;
use axum::response::IntoResponse;
use chrono::{DateTime, Utc};
use serde::Deserialize;
use utoipa::ToSchema;
use uuid::Uuid;

use crate::AppState;
use crate::cards::{CardBody, CardView, CategoryName, ReviewSubmission, ScheduledCard};
use crate::error::AppError;
use crate::http::extract::{AuthUser, JsonBody, PathParam, RateLimited};
use crate::rate_limit::{Seen, Write};

/// Body of `PATCH /cards/{id}`.
#[derive(Deserialize, ToSchema)]
pub(crate) struct UpdateCard {
    /// New Markdown body; omitted to keep the current one.
    #[schema(max_length = 1024)]
    body: Option<String>,
    /// Category to move the card to; omitted to keep the current one.
    category: Option<String>,
}

#[utoipa::path(
    get,
    path = "/cards/{id}",
    security(("bearer_auth" = [])),
    params(("id" = String, Path, description = "Card id")),
    responses(
        (status = 200, body = CardView),
        (status = 401, description = "Missing or invalid access token"),
        (status = 404, description = "Card not found"),
        (status = 422, description = "Malformed card id"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn get_card(
    State(state): State<AppState>,
    auth: AuthUser,
    PathParam(id): PathParam<Uuid>,
) -> Result<Json<CardView>, AppError> {
    Ok(Json(state.cards().get(auth.user_id, id).await?))
}

#[utoipa::path(
    patch,
    path = "/cards/{id}",
    security(("bearer_auth" = [])),
    params(("id" = String, Path, description = "Card id")),
    request_body = UpdateCard,
    responses(
        (status = 200, body = CardView),
        (status = 429, description = "Too many write requests"),
        (status = 400, description = "Malformed JSON"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 404, description = "Card or category not found"),
        (status = 413, description = "Body too large"),
        (status = 415, description = "Body is not JSON"),
        (status = 422, description = "No field to update, or a field is invalid"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn update_card(
    State(state): State<AppState>,
    RateLimited { user_id, .. }: RateLimited<Write>,
    PathParam(id): PathParam<Uuid>,
    JsonBody(body): JsonBody<UpdateCard>,
) -> Result<Json<CardView>, AppError> {
    if body.body.is_none() && body.category.is_none() {
        return Err(AppError::UnprocessableEntity);
    }
    let category = body
        .category
        .as_deref()
        .map(CategoryName::parse)
        .transpose()?;
    let card_body = body.body.map(CardBody::parse).transpose()?;
    Ok(Json(
        state
            .cards()
            .update(user_id, id, card_body, category)
            .await?,
    ))
}

#[utoipa::path(
    delete,
    path = "/cards/{id}",
    security(("bearer_auth" = [])),
    params(("id" = String, Path, description = "Card id")),
    responses(
        (status = 204, description = "Card deleted"),
        (status = 429, description = "Too many write requests"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 404, description = "Card not found"),
        (status = 422, description = "Malformed card id"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn delete_card(
    State(state): State<AppState>,
    RateLimited { user_id, .. }: RateLimited<Write>,
    PathParam(id): PathParam<Uuid>,
) -> Result<StatusCode, AppError> {
    state.cards().delete(user_id, id).await?;
    Ok(StatusCode::NO_CONTENT)
}

/// Body of `POST /cards/{id}/reviews`.
#[derive(Deserialize, ToSchema)]
pub(crate) struct ReviewCard {
    /// Client-generated id that makes a retry idempotent.
    review_id: Uuid,
    /// How well the card was recalled: 1 again, 2 hard, 3 good, 4 easy.
    rating: i16,
    /// When the card was reviewed, as RFC 3339 with a time zone.
    reviewed_at: DateTime<Utc>,
}

#[utoipa::path(
    post,
    path = "/cards/{id}/seen",
    security(("bearer_auth" = [])),
    params(("id" = String, Path, description = "Card id")),
    responses(
        (status = 204, description = "Card marked as seen"),
        (status = 429, description = "Too many requests"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 404, description = "Card not found"),
        (status = 422, description = "Malformed card id"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn seen_card(
    State(state): State<AppState>,
    RateLimited { user_id, .. }: RateLimited<Seen>,
    PathParam(id): PathParam<Uuid>,
) -> Result<StatusCode, AppError> {
    state.cards().seen(user_id, id).await?;
    Ok(StatusCode::NO_CONTENT)
}

#[utoipa::path(
    post,
    path = "/cards/{id}/reviews",
    security(("bearer_auth" = [])),
    params(("id" = String, Path, description = "Card id")),
    request_body = ReviewCard,
    responses(
        (status = 201, body = ScheduledCard, description = "Review recorded"),
        (status = 200, body = ScheduledCard, description = "Review was already recorded"),
        (status = 400, description = "Malformed JSON"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 404, description = "Card not found"),
        (status = 409, description = "Review id was used for a different review"),
        (status = 413, description = "Body too large"),
        (status = 415, description = "Body is not JSON"),
        (status = 422, description = "Invalid rating or review time"),
        (status = 429, description = "Too many write requests"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn review_card(
    State(state): State<AppState>,
    RateLimited { user_id, .. }: RateLimited<Write>,
    PathParam(id): PathParam<Uuid>,
    JsonBody(body): JsonBody<ReviewCard>,
) -> Result<impl IntoResponse, AppError> {
    let submission = ReviewSubmission::parse(body.review_id, body.rating, body.reviewed_at)?;
    let (card, created) = state.cards().review(user_id, id, submission).await?;
    let status = if created {
        StatusCode::CREATED
    } else {
        StatusCode::OK
    };
    Ok((status, Json(card)))
}
