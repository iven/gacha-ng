//! Extractors shared by the endpoints: the authenticated user and JSON bodies.

use axum::extract::rejection::{BytesRejection, FailedToBufferBody, JsonRejection};
use axum::extract::{FromRequest, FromRequestParts, Json, Path, Query, Request};
use axum::http::header::AUTHORIZATION;
use axum::http::request::Parts;
use serde::de::DeserializeOwned;
use std::marker::PhantomData;
use uuid::Uuid;

use crate::AppState;
use crate::auth::AuthError;
use crate::error::AppError;
use crate::rate_limit::Bucket;

/// The user a verified Bearer token belongs to.
pub(crate) struct AuthUser {
    pub(crate) user_id: Uuid,
}

impl FromRequestParts<AppState> for AuthUser {
    type Rejection = AppError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        let token = bearer_token(parts)?;
        let claims = state
            .auth()
            .verify(token)
            .await
            .map_err(|error| match error {
                AuthError::Invalid => AppError::InvalidToken,
                AuthError::Unavailable => AppError::AuthUnavailable,
            })?;
        let user_id = Uuid::parse_str(&claims.sub).map_err(|_| AppError::InvalidToken)?;
        Ok(Self { user_id })
    }
}

/// A JSON request body whose rejections use the server's error contract.
pub(crate) struct JsonBody<T>(pub(crate) T);

impl<T> FromRequest<AppState> for JsonBody<T>
where
    Json<T>: FromRequest<AppState, Rejection = JsonRejection>,
{
    type Rejection = AppError;

    async fn from_request(request: Request, state: &AppState) -> Result<Self, Self::Rejection> {
        Json::<T>::from_request(request, state)
            .await
            .map(|Json(value)| Self(value))
            .map_err(map_json_rejection)
    }
}

/// Query parameters whose parse failures use the server's error contract.
pub(crate) struct QueryArgs<T>(pub(crate) T);

impl<T> FromRequestParts<AppState> for QueryArgs<T>
where
    T: DeserializeOwned,
{
    type Rejection = AppError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        Query::<T>::from_request_parts(parts, state)
            .await
            .map(|Query(value)| Self(value))
            .map_err(|_| AppError::UnprocessableEntity)
    }
}

/// The authenticated user of a request that passed the rate limit of bucket `B`.
///
/// Extracting it runs authentication first and counts the request against the
/// bucket, so a handler never reads a body for a request that is already over
/// the limit.
pub(crate) struct RateLimited<B> {
    pub(crate) user_id: Uuid,
    bucket: PhantomData<B>,
}

impl<B: Bucket + Send + Sync> FromRequestParts<AppState> for RateLimited<B> {
    type Rejection = AppError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        let auth = AuthUser::from_request_parts(parts, state).await?;
        match state.rate_limit().check(auth.user_id, B::default()).await {
            Ok(None) => Ok(Self {
                user_id: auth.user_id,
                bucket: PhantomData,
            }),
            Ok(Some(retry_after)) => Err(AppError::RateLimited(retry_after)),
            Err(error) => {
                tracing::error!(error = ?error, "rate limit check failed");
                Err(AppError::DatabaseUnavailable)
            }
        }
    }
}

/// A path parameter whose parse failures use the server's error contract.
pub(crate) struct PathParam<T>(pub(crate) T);

impl<T> FromRequestParts<AppState> for PathParam<T>
where
    T: DeserializeOwned + Send,
{
    type Rejection = AppError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        Path::<T>::from_request_parts(parts, state)
            .await
            .map(|Path(value)| Self(value))
            .map_err(|_| AppError::UnprocessableEntity)
    }
}

/// Maps a body rejection to the status the contract assigns it.
fn map_json_rejection(rejection: JsonRejection) -> AppError {
    match rejection {
        JsonRejection::JsonDataError(_) => AppError::UnprocessableEntity,
        JsonRejection::JsonSyntaxError(_) => AppError::BadRequest,
        JsonRejection::MissingJsonContentType(_) => AppError::UnsupportedMediaType,
        JsonRejection::BytesRejection(BytesRejection::FailedToBufferBody(
            FailedToBufferBody::LengthLimitError(_),
        )) => AppError::PayloadTooLarge,
        _ => AppError::BadRequest,
    }
}

/// Extracts the credentials of an `Authorization: Bearer <token>` header.
fn bearer_token(parts: &Parts) -> Result<&str, AppError> {
    let value = parts
        .headers
        .get(AUTHORIZATION)
        .and_then(|value| value.to_str().ok())
        .ok_or(AppError::Unauthorized)?;
    let (scheme, token) = value.split_once(' ').ok_or(AppError::Unauthorized)?;
    // RFC 7235 makes the scheme case-insensitive.
    if !scheme.eq_ignore_ascii_case("bearer") {
        return Err(AppError::Unauthorized);
    }
    let token = token.trim();
    if token.is_empty() {
        return Err(AppError::InvalidToken);
    }
    Ok(token)
}
