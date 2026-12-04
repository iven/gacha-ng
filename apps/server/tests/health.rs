mod common;

use axum::http::StatusCode;

#[tokio::test]
async fn reports_ok() {
    let (status, body) = common::get_json("/healthz").await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["status"], "ok");
}
