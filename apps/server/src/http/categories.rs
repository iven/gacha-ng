//! Category endpoints.

use axum::Json;
use axum::extract::State;
use axum::http::StatusCode;
use axum::http::header::LOCATION;
use axum::response::IntoResponse;
use percent_encoding::{NON_ALPHANUMERIC, utf8_percent_encode};
use serde::Deserialize;
use utoipa::ToSchema;

use crate::AppState;
use crate::cards::CategoryName;
use crate::error::AppError;
use crate::http::extract::{AuthUser, JsonBody, PathParam, RateLimited};
use crate::rate_limit::Write;

/// Body of `POST /categories` and `PATCH /categories/{name}`.
#[derive(Deserialize, ToSchema)]
pub(crate) struct CategoryBody {
    /// Category name.
    name: String,
}

#[utoipa::path(
    get,
    path = "/categories",
    security(("bearer_auth" = [])),
    responses(
        (status = 200, body = Vec<String>),
        (status = 401, description = "Missing or invalid access token"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn list_categories(
    State(state): State<AppState>,
    auth: AuthUser,
) -> Result<Json<Vec<String>>, AppError> {
    Ok(Json(state.cards().list_categories(auth.user_id).await?))
}

#[utoipa::path(
    post,
    path = "/categories",
    security(("bearer_auth" = [])),
    request_body = CategoryBody,
    responses(
        (status = 201, body = String),
        (status = 429, description = "Too many write requests"),
        (status = 400, description = "Malformed JSON"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 409, description = "Category already exists"),
        (status = 413, description = "Body too large"),
        (status = 415, description = "Body is not JSON"),
        (status = 422, description = "Invalid category name"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn create_category(
    State(state): State<AppState>,
    RateLimited { user_id, .. }: RateLimited<Write>,
    JsonBody(body): JsonBody<CategoryBody>,
) -> Result<impl IntoResponse, AppError> {
    let name = CategoryName::parse(&body.name)?;
    let name = state.cards().create_category(user_id, name).await?;
    let location = format!(
        "/categories/{}",
        utf8_percent_encode(&name, NON_ALPHANUMERIC)
    );
    Ok((StatusCode::CREATED, [(LOCATION, location)], Json(name)))
}

#[utoipa::path(
    patch,
    path = "/categories/{name}",
    security(("bearer_auth" = [])),
    params(("name" = String, Path, description = "Current category name")),
    request_body = CategoryBody,
    responses(
        (status = 200, body = String),
        (status = 429, description = "Too many write requests"),
        (status = 400, description = "Malformed JSON"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 404, description = "Category not found"),
        (status = 409, description = "Target name is taken or reserved"),
        (status = 413, description = "Body too large"),
        (status = 415, description = "Body is not JSON"),
        (status = 422, description = "Invalid category name"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn rename_category(
    State(state): State<AppState>,
    RateLimited { user_id, .. }: RateLimited<Write>,
    PathParam(name): PathParam<String>,
    JsonBody(body): JsonBody<CategoryBody>,
) -> Result<Json<String>, AppError> {
    let from = CategoryName::parse(&name)?;
    let to = CategoryName::parse(&body.name)?;
    let name = state.cards().rename_category(user_id, from, to).await?;
    Ok(Json(name))
}

#[utoipa::path(
    delete,
    path = "/categories/{name}",
    security(("bearer_auth" = [])),
    params(("name" = String, Path, description = "Category name")),
    responses(
        (status = 204, description = "Category and its cards deleted"),
        (status = 429, description = "Too many write requests"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 404, description = "Category not found"),
        (status = 409, description = "The default category cannot be deleted"),
        (status = 422, description = "Invalid category name"),
        (status = 503, description = "Database unavailable"),
    )
)]
pub(crate) async fn delete_category(
    State(state): State<AppState>,
    RateLimited { user_id, .. }: RateLimited<Write>,
    PathParam(name): PathParam<String>,
) -> Result<StatusCode, AppError> {
    let name = CategoryName::parse(&name)?;
    state.cards().delete_category(user_id, name).await?;
    Ok(StatusCode::NO_CONTENT)
}
