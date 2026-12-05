//! Client-facing error responses.

use axum::{
    BoxError, Json,
    http::StatusCode,
    response::{IntoResponse, Response},
};
use serde::Serialize;
use tracing::error;

/// Error returned by HTTP handlers.
#[derive(Debug)]
pub(crate) enum AppError {
    NotFound,
    MethodNotAllowed,
    DatabaseUnavailable,
    /// Not produced by any handler yet; the error-contract test constructs it.
    #[allow(dead_code)]
    Internal(BoxError),
}

impl AppError {
    /// Builds a 500 error from an internal source. The source is logged, never
    /// sent to the client.
    #[allow(dead_code)]
    pub(crate) fn internal(source: impl Into<BoxError>) -> Self {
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
        let (status, code, message) = match self {
            Self::NotFound => (StatusCode::NOT_FOUND, "not_found", "not found"),
            Self::MethodNotAllowed => (
                StatusCode::METHOD_NOT_ALLOWED,
                "method_not_allowed",
                "method not allowed",
            ),
            Self::DatabaseUnavailable => (
                StatusCode::SERVICE_UNAVAILABLE,
                "unavailable",
                "database unavailable",
            ),
            Self::Internal(source) => {
                error!(error = ?source, "unhandled error");
                (
                    StatusCode::INTERNAL_SERVER_ERROR,
                    "internal",
                    "internal server error",
                )
            }
        };

        (status, Json(ErrorBody { code, message })).into_response()
    }
}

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
    async fn unavailable_contract() {
        let (status, json) = body_json(AppError::DatabaseUnavailable).await;
        assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
        assert_eq!(
            json,
            serde_json::json!({"code": "unavailable", "message": "database unavailable"})
        );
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
