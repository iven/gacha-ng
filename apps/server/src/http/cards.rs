//! Card endpoints.

use axum::Json;
use axum::extract::State;
use axum::http::StatusCode;
use axum::http::header::LOCATION;
use axum::response::IntoResponse;
use serde::Deserialize;
use utoipa::{IntoParams, ToSchema};
use uuid::Uuid;

use crate::AppState;
use crate::cards::{CardPage, CardView, CardsError, CategoryName, ListCards};
use crate::error::AppError;
use crate::http::extract::{AuthUser, JsonBody, PathParam, QueryArgs, RateLimited};

/// Query parameters of `GET /cards`.
///
/// `limit` and `offset` stay strings so a non-numeric value becomes the same
/// 422 as an out-of-range one.
#[derive(Deserialize, IntoParams)]
#[into_params(parameter_in = Query)]
pub(crate) struct ListCardsQuery {
    /// Only return cards in this category.
    category: Option<String>,
    /// Page size, between 1 and 200; defaults to 100.
    #[param(value_type = Option<i64>)]
    limit: Option<String>,
    /// Number of cards to skip; defaults to 0.
    #[param(value_type = Option<i64>)]
    offset: Option<String>,
}

impl ListCardsQuery {
    fn into_params(self) -> Result<ListCards, CardsError> {
        ListCards::new(
            self.category.as_deref(),
            self.limit.as_deref(),
            self.offset.as_deref(),
        )
    }
}

/// Body of `POST /cards`.
#[derive(Deserialize, ToSchema)]
pub(crate) struct CreateCard {
    /// Markdown body of the card; may be empty.
    body: String,
    /// Target category; defaults to `Uncategorized`.
    category: Option<String>,
}

/// Body of `PATCH /cards/{id}`.
#[derive(Deserialize, ToSchema)]
pub(crate) struct UpdateCard {
    /// New Markdown body; omitted to keep the current one.
    body: Option<String>,
    /// Category to move the card to; omitted to keep the current one.
    category: Option<String>,
}

#[utoipa::path(
    get,
    path = "/cards",
    security(("bearer_auth" = [])),
    params(ListCardsQuery),
    responses(
        (status = 200, body = CardPage),
        (status = 401, description = "Missing or invalid access token"),
        (status = 422, description = "Invalid pagination parameters"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn list_cards(
    State(state): State<AppState>,
    auth: AuthUser,
    QueryArgs(query): QueryArgs<ListCardsQuery>,
) -> Result<Json<CardPage>, AppError> {
    let list = query.into_params()?;
    Ok(Json(state.cards().list(auth.user_id, list).await?))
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
    post,
    path = "/cards",
    security(("bearer_auth" = [])),
    request_body = CreateCard,
    responses(
        (status = 201, body = CardView),
        (status = 429, description = "Too many write requests"),
        (status = 400, description = "Malformed JSON"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 404, description = "Category not found"),
        (status = 413, description = "Body too large"),
        (status = 415, description = "Body is not JSON"),
        (status = 422, description = "Invalid field"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn create_card(
    State(state): State<AppState>,
    RateLimited(auth): RateLimited,
    JsonBody(body): JsonBody<CreateCard>,
) -> Result<impl IntoResponse, AppError> {
    let category = body
        .category
        .as_deref()
        .map(CategoryName::parse)
        .transpose()?;
    let card = state
        .cards()
        .create(auth.user_id, body.body, category)
        .await?;
    let location = format!("/cards/{}", card.id);
    Ok((StatusCode::CREATED, [(LOCATION, location)], Json(card)))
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
    RateLimited(auth): RateLimited,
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
    Ok(Json(
        state
            .cards()
            .update(auth.user_id, id, body.body, category)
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
    RateLimited(auth): RateLimited,
    PathParam(id): PathParam<Uuid>,
) -> Result<StatusCode, AppError> {
    state.cards().delete(auth.user_id, id).await?;
    Ok(StatusCode::NO_CONTENT)
}
