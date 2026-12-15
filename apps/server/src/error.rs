//! Client-facing error responses.

use std::error::Error;

use axum::{
    Json,
    http::{
        HeaderValue, StatusCode,
        header::{RETRY_AFTER, WWW_AUTHENTICATE},
    },
    response::{IntoResponse, Response},
};
use serde::Serialize;
use tracing::error;

/// Error returned by HTTP handlers.
#[derive(Debug)]
pub(crate) enum AppError {
    NotFound,
    MethodNotAllowed,
    /// The request body is not valid JSON.
    BadRequest,
    /// The request body exceeds the accepted size.
    PayloadTooLarge,
    /// The request body is not declared as JSON.
    UnsupportedMediaType,
    /// The request conflicts with the current state.
    Conflict,
    /// A review id was reused for a different review.
    ReviewConflict,
    /// The request is understood but its fields are invalid.
    UnprocessableEntity,
    /// The request took longer than the server allows.
    RequestTimeout,
    /// The user sent too many write requests; the value is the retry delay in
    /// seconds.
    RateLimited(u64),
    DatabaseUnavailable,
    /// The request carried no Bearer credentials.
    Unauthorized,
    /// The request carried Bearer credentials that failed verification.
    InvalidToken,
    /// Signing keys could not be fetched, so the token could not be checked.
    AuthUnavailable,
    /// An unexpected failure; the source is logged, never sent to the client.
    Internal(Box<dyn Error + Send + Sync>),
}

impl AppError {
    /// Builds a 500 error from an internal source. The source is logged, never
    /// sent to the client.
    pub(crate) fn internal(source: impl Into<Box<dyn Error + Send + Sync>>) -> Self {
        Self::Internal(source.into())
    }
}

/// Body of every error response.
#[derive(Serialize)]
struct ErrorBody {
    code: &'static str,
    message: &'static str,
}

impl IntoResponse for AppError {
    fn into_response(self) -> Response {
        let (status, code, message, challenge) = match &self {
            Self::NotFound => (StatusCode::NOT_FOUND, "not_found", "not found", None),
            Self::MethodNotAllowed => (
                StatusCode::METHOD_NOT_ALLOWED,
                "method_not_allowed",
                "method not allowed",
                None,
            ),
            Self::BadRequest => (
                StatusCode::BAD_REQUEST,
                "bad_request",
                "invalid request body",
                None,
            ),
            Self::PayloadTooLarge => (
                StatusCode::PAYLOAD_TOO_LARGE,
                "payload_too_large",
                "payload too large",
                None,
            ),
            Self::UnsupportedMediaType => (
                StatusCode::UNSUPPORTED_MEDIA_TYPE,
                "unsupported_media_type",
                "unsupported media type",
                None,
            ),
            Self::Conflict => (StatusCode::CONFLICT, "conflict", "conflict", None),
            Self::ReviewConflict => (
                StatusCode::CONFLICT,
                "review_conflict",
                "review id was used for a different review",
                None,
            ),
            Self::UnprocessableEntity => (
                StatusCode::UNPROCESSABLE_ENTITY,
                "unprocessable_entity",
                "unprocessable entity",
                None,
            ),
            Self::RequestTimeout => (
                StatusCode::REQUEST_TIMEOUT,
                "request_timeout",
                "request timed out",
                None,
            ),
            Self::DatabaseUnavailable => (
                StatusCode::SERVICE_UNAVAILABLE,
                "unavailable",
                "database unavailable",
                None,
            ),
            Self::Unauthorized => (
                StatusCode::UNAUTHORIZED,
                "unauthorized",
                "unauthorized",
                Some(BEARER_CHALLENGE),
            ),
            Self::InvalidToken => (
                StatusCode::UNAUTHORIZED,
                "unauthorized",
                "unauthorized",
                Some(INVALID_TOKEN_CHALLENGE),
            ),
            Self::AuthUnavailable => (
                StatusCode::SERVICE_UNAVAILABLE,
                "unavailable",
                "authentication unavailable",
                None,
            ),
            Self::RateLimited(_) => (
                StatusCode::TOO_MANY_REQUESTS,
                "rate_limited",
                "too many requests",
                None,
            ),
            Self::Internal(source) => {
                error!(error = ?source, "unhandled error");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "internal",
                    "internal server error",
                    None,
                )
            }
        };

        let mut response = (status, Json(ErrorBody { code, message })).into_response();
        if let Some(challenge) = challenge {
            response
                .headers_mut()
                .insert(WWW_AUTHENTICATE, HeaderValue::from_static(challenge));
        }
        if let Self::RateLimited(retry_after) = &self {
            response.headers_mut().insert(
                RETRY_AFTER,
                HeaderValue::from_str(&retry_after.to_string())
                    .expect("a decimal number is a valid header value"),
            );
        }
        response
    }
}

/// Challenge for a request that carried no credentials (RFC 6750 §3.1).
const BEARER_CHALLENGE: &str = "Bearer";
/// Challenge for a request whose Bearer token failed verification.
const INVALID_TOKEN_CHALLENGE: &str = r#"Bearer error="invalid_token""#;

#[cfg(test)]
mod tests {
    use axum::body::to_bytes;

    use super::*;

    async fn body_json(error: AppError) -> (StatusCode, serde_json::Value) {
        let response = error.into_response();
        let status = response.status();
        let raw = to_bytes(response.into_body(), usize::MAX).await.unwrap();
        (status, serde_json::from_slice(&raw).unwrap())
    }

    #[tokio::test]
    async fn not_found_contract() {
        let (status, json) = body_json(AppError::NotFound).await;
        assert_eq!(status, StatusCode::NOT_FOUND);
        assert_eq!(
            json,
            serde_json::json!({"code": "not_found", "message": "not found"})
        );
    }

    #[tokio::test]
    async fn method_not_allowed_contract() {
        let (status, json) = body_json(AppError::MethodNotAllowed).await;
        assert_eq!(status, StatusCode::METHOD_NOT_ALLOWED);
        assert_eq!(
            json,
            serde_json::json!({"code": "method_not_allowed", "message": "method not allowed"})
        );
    }

    #[tokio::test]
    async fn rate_limited_contract() {
        let response = AppError::RateLimited(42).into_response();
        assert_eq!(response.status(), StatusCode::TOO_MANY_REQUESTS);
        assert_eq!(response.headers()[RETRY_AFTER], "42");
        let raw = to_bytes(response.into_body(), usize::MAX).await.unwrap();
        let json: serde_json::Value = serde_json::from_slice(&raw).unwrap();
        assert_eq!(
            json,
            serde_json::json!({"code": "rate_limited", "message": "too many requests"})
        );
    }

    #[tokio::test]
    async fn review_conflict_contract() {
        let (status, json) = body_json(AppError::ReviewConflict).await;
        assert_eq!(status, StatusCode::CONFLICT);
        assert_eq!(
            json,
            serde_json::json!({
                "code": "review_conflict",
                "message": "review id was used for a different review"
            })
        );
    }

    #[tokio::test]
    async fn unavailable_contract() {
        let (status, json) = body_json(AppError::DatabaseUnavailable).await;
        assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
        assert_eq!(
            json,
            serde_json::json!({"code": "unavailable", "message": "database unavailable"})
        );
    }

    async fn challenge(error: AppError) -> Option<String> {
        error
            .into_response()
            .headers()
            .get(WWW_AUTHENTICATE)
            .map(|value| value.to_str().unwrap().to_owned())
    }

    #[tokio::test]
    async fn unauthorized_contract() {
        let (status, json) = body_json(AppError::Unauthorized).await;
        assert_eq!(status, StatusCode::UNAUTHORIZED);
        assert_eq!(
            json,
            serde_json::json!({"code": "unauthorized", "message": "unauthorized"})
        );
        assert_eq!(
            challenge(AppError::Unauthorized).await.as_deref(),
            Some("Bearer")
        );
    }

    #[tokio::test]
    async fn invalid_token_contract() {
        let (status, json) = body_json(AppError::InvalidToken).await;
        assert_eq!(status, StatusCode::UNAUTHORIZED);
        assert_eq!(
            json,
            serde_json::json!({"code": "unauthorized", "message": "unauthorized"})
        );
        assert_eq!(
            challenge(AppError::InvalidToken).await.as_deref(),
            Some(r#"Bearer error="invalid_token""#)
        );
    }

    #[tokio::test]
    async fn auth_unavailable_contract() {
        let (status, json) = body_json(AppError::AuthUnavailable).await;
        assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
        assert_eq!(
            json,
            serde_json::json!({"code": "unavailable", "message": "authentication unavailable"})
        );
        assert_eq!(challenge(AppError::AuthUnavailable).await, None);
    }

    #[tokio::test]
    async fn internal_hides_source() {
        let (status, json) = body_json(AppError::internal(std::io::Error::other(
            "secret-db-detail",
        )))
        .await;
        assert_eq!(status, StatusCode::INTERNAL_SERVER_ERROR);
        assert_eq!(
            json,
            serde_json::json!({"code": "internal", "message": "internal server error"})
        );
    }
}
