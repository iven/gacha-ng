//! Helpers shared by the route tests.

use axum::body::{Body, to_bytes};
use axum::http::{Request, StatusCode};
use gacha_server::app;
use serde_json::Value;
use tower::ServiceExt;

/// Sends a GET request to `uri` and returns the status with the JSON body.
pub async fn get_json(uri: &str) -> (StatusCode, Value) {
    let response = app()
        .oneshot(Request::builder().uri(uri).body(Body::empty()).unwrap())
        .await
        .unwrap();
    let status = response.status();
    let body = to_bytes(response.into_body(), usize::MAX).await.unwrap();
    (status, serde_json::from_slice(&body).unwrap())
}
