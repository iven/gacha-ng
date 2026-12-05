//! Helpers shared by the route tests.

#![allow(dead_code)] // each test binary uses a different part of this module

#[cfg(feature = "db-tests")]
pub mod client;
pub mod jwks;

use axum::Router;
use axum::body::{Body, to_bytes};
use axum::http::{HeaderMap, Method, Request, StatusCode};
use gacha_server::{AppState, JwtVerifier, app, connect_options};
use serde_json::Value;
#[cfg(feature = "db-tests")]
use sqlx::postgres::PgPool;
use sqlx::postgres::PgPoolOptions;
use tower::ServiceExt;

const UNREACHABLE_DB: &str = "postgres://postgres:postgres@127.0.0.1:1/postgres";
/// Routes without authentication never contact the JWKS endpoint.
const UNUSED_SUPABASE_URL: &str = "https://unused.invalid";

/// Builds state whose pool never connects, so route tests need no database.
/// Tokens are verified against the project at `supabase_url`.
pub fn state(supabase_url: &str) -> AppState {
    let options = connect_options(UNREACHABLE_DB).expect("test database url is valid");
    let pool = PgPoolOptions::new()
        .max_connections(1)
        .connect_lazy_with(options);
    let verifier = JwtVerifier::new(supabase_url).expect("test verifier builds");
    AppState::new(pool, verifier)
}

/// State for routes that need no authentication.
pub fn test_state() -> AppState {
    state(UNUSED_SUPABASE_URL)
}

/// State backed by a real database, for tests that need one.
#[cfg(feature = "db-tests")]
pub fn db_state(pool: PgPool, supabase_url: &str) -> AppState {
    let verifier = JwtVerifier::new(supabase_url).expect("test verifier builds");
    AppState::new(pool, verifier)
}

/// Sends a request built with `method` and `uri` and returns the status,
/// response headers and JSON body.
pub async fn request_json(method: Method, uri: &str) -> (StatusCode, HeaderMap, Value) {
    let request = Request::builder()
        .method(method)
        .uri(uri)
        .body(Body::empty())
        .unwrap();
    send(app(test_state()), request).await
}

/// Sends `request` to `app` and returns the status, response headers and raw
/// body.
pub async fn send_raw(app: Router, request: Request<Body>) -> (StatusCode, HeaderMap, Vec<u8>) {
    let response = app.oneshot(request).await.unwrap();

    let status = response.status();
    let headers = response.headers().clone();
    let body = to_bytes(response.into_body(), usize::MAX).await.unwrap();
    (status, headers, body.to_vec())
}

/// Sends `request` to `app` and returns the status, response headers and JSON
/// body.
pub async fn send(app: Router, request: Request<Body>) -> (StatusCode, HeaderMap, Value) {
    let (status, headers, body) = send_raw(app, request).await;
    (status, headers, json_body(&body))
}

/// Parses a JSON body; a non-JSON body is a contract violation, so surface its
/// text.
pub fn json_body(body: &[u8]) -> Value {
    serde_json::from_slice(body)
        .unwrap_or_else(|_| panic!("{:?} is not JSON", String::from_utf8_lossy(body)))
}
