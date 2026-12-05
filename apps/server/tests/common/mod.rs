//! Helpers shared by the route tests.

use axum::body::{Body, to_bytes};
use axum::http::{HeaderMap, Method, Request, StatusCode};
use gacha_server::{AppState, app, connect_options};
use serde_json::Value;
use sqlx::postgres::PgPoolOptions;
use tower::ServiceExt;

const UNREACHABLE_DB: &str = "postgres://postgres:postgres@127.0.0.1:1/postgres";

/// Builds state whose pool never connects, so route tests need no database.
fn test_state() -> AppState {
    let options = connect_options(UNREACHABLE_DB).expect("test database url is valid");
    let pool = PgPoolOptions::new()
        .max_connections(1)
        .connect_lazy_with(options);
    AppState::new(pool)
}

/// Sends a bodiless request with `method` to `uri` and returns the status,
/// response headers and JSON body.
pub async fn request_json(method: Method, uri: &str) -> (StatusCode, HeaderMap, Value) {
    let request = Request::builder()
        .method(method)
        .uri(uri)
        .body(Body::empty())
        .unwrap();
    let response = app(test_state()).oneshot(request).await.unwrap();

    let status = response.status();
    let headers = response.headers().clone();
    let body = to_bytes(response.into_body(), usize::MAX).await.unwrap();
    (status, headers, serde_json::from_slice(&body).unwrap())
}
