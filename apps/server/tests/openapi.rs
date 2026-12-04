mod common;

use axum::http::StatusCode;

#[tokio::test]
async fn documents_healthz_only() {
    let (status, body) = common::get_json("/openapi.json").await;
    assert_eq!(status, StatusCode::OK);

    let paths = body["paths"].as_object().unwrap();
    assert_eq!(paths.len(), 1);
    assert!(paths.contains_key("/healthz"));
}
