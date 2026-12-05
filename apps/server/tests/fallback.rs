mod common;

use axum::http::{Method, StatusCode};

#[tokio::test]
async fn unknown_path_returns_not_found_contract() {
    let (status, _, body) = common::request_json(Method::GET, "/nope").await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    assert_eq!(
        body,
        serde_json::json!({"code": "not_found", "message": "not found"})
    );
}

#[tokio::test]
async fn unsupported_method_returns_method_not_allowed_contract() {
    let (status, headers, body) = common::request_json(Method::POST, "/healthz").await;
    assert_eq!(status, StatusCode::METHOD_NOT_ALLOWED);
    assert_eq!(headers["allow"], "GET,HEAD");
    assert_eq!(
        body,
        serde_json::json!({"code": "method_not_allowed", "message": "method not allowed"})
    );
}
