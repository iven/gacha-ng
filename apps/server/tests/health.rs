mod common;

use axum::http::{Method, StatusCode};

#[tokio::test]
async fn reports_ok() {
    let (status, _, body) = common::request_json(Method::GET, "/healthz").await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["status"], "ok");
}
