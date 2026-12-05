//! Extractor for the authenticated user.

use axum::extract::FromRequestParts;
use axum::http::header::AUTHORIZATION;
use axum::http::request::Parts;

use crate::AppState;
use crate::auth::AuthError;
use crate::error::AppError;

/// The user a verified Bearer token belongs to.
pub(crate) struct AuthUser {
    pub(crate) user_id: String,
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
        Ok(Self {
            user_id: claims.sub,
        })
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
