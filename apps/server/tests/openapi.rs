mod common;

use axum::http::{Method, StatusCode};

#[tokio::test]
async fn documents_healthz_only() {
    let (status, _, body) = common::request_json(Method::GET, "/openapi.json").await;
    assert_eq!(status, StatusCode::OK);

    let paths = body["paths"].as_object().unwrap();
    assert_eq!(paths.len(), 1);
    assert!(paths.contains_key("/healthz"));
}
