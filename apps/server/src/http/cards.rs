//! Collection endpoints of cards.

use axum::Json;
use axum::extract::State;
use axum::http::StatusCode;
use axum::http::header::LOCATION;
use axum::response::IntoResponse;
use serde::Deserialize;
use utoipa::{IntoParams, ToSchema};

use crate::AppState;
use crate::cards::{CardBody, CardPage, CardView, CardsError, CategoryName, ListCards};
use crate::error::AppError;
use crate::http::extract::{AuthUser, JsonBody, QueryArgs, RateLimited};
use crate::rate_limit::Write;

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
    #[schema(max_length = 1024)]
    body: String,
    /// Target category; defaults to `Uncategorized`.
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
    RateLimited { user_id, .. }: RateLimited<Write>,
    JsonBody(body): JsonBody<CreateCard>,
) -> Result<impl IntoResponse, AppError> {
    let category = body
        .category
        .as_deref()
        .map(CategoryName::parse)
        .transpose()?;
    let card_body = CardBody::parse(body.body)?;
    let card = state.cards().create(user_id, card_body, category).await?;
    let location = format!("/cards/{}", card.id);
    Ok((StatusCode::CREATED, [(LOCATION, location)], Json(card)))
}

#[cfg(test)]
mod tests {
    use utoipa::PartialSchema;
    use utoipa::openapi::RefOr;
    use utoipa::openapi::schema::Schema;

    use super::*;
    use crate::cards::MAX_BODY_CHARS;
    use crate::http::card::UpdateCard;

    #[test]
    fn documented_body_limit_matches_the_validated_one() {
        for (name, schema) in [
            ("CreateCard", CreateCard::schema()),
            ("UpdateCard", UpdateCard::schema()),
        ] {
            let RefOr::T(Schema::Object(object)) = schema else {
                panic!("{name} is documented as an inline object");
            };
            let RefOr::T(Schema::Object(body)) = object
                .properties
                .get("body")
                .expect("the body field is documented")
            else {
                panic!("{name}.body is documented as a string");
            };
            assert_eq!(body.max_length, Some(MAX_BODY_CHARS), "{name}");
        }
    }
}
