mod common;

use axum::http::{Method, StatusCode};

#[tokio::test]
async fn reports_unavailable_without_database() {
    let (status, _, body) = common::request_json(Method::GET, "/readyz").await;
    assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(
        body,
        serde_json::json!({"code": "unavailable", "message": "database unavailable"})
    );
}

#[tokio::test]
async fn unsupported_method_returns_method_not_allowed_contract() {
    let (status, headers, body) = common::request_json(Method::POST, "/readyz").await;
    assert_eq!(status, StatusCode::METHOD_NOT_ALLOWED);
    assert_eq!(headers["allow"], "GET,HEAD");
    assert_eq!(
        body,
        serde_json::json!({"code": "method_not_allowed", "message": "method not allowed"})
    );
}
