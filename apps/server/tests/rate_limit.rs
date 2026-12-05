#![cfg(feature = "db-tests")]

//! Per-user write rate limiting against a real database.

mod common;

use axum::body::Body;
use axum::http::header::{AUTHORIZATION, CONTENT_TYPE, RETRY_AFTER};
use axum::http::{HeaderMap, Method, Request, StatusCode};
use common::client::{Client, USER_A};
use serde_json::{Value, json};
use sqlx::PgPool;
use uuid::Uuid;

/// Waits out the tail of the current minute when it is about to end, so a
/// window cannot roll over between setting its row and sending the request
/// that reads it.
async fn avoid_window_rollover(pool: &PgPool) {
    let remaining: f64 = sqlx::query_scalar(
        "select extract(epoch from
             date_trunc('minute', now()) + interval '1 minute' - now()
         )::float8",
    )
    .fetch_one(pool)
    .await
    .unwrap();
    if remaining < 1.0 {
        tokio::time::sleep(std::time::Duration::from_secs_f64(remaining + 0.05)).await;
    }
}

/// Puts the rate limit row of `user` at `count` in the window starting
/// `offset_minutes` minutes from now.
async fn set_window(pool: &PgPool, count: i32, offset_minutes: i32) {
    sqlx::query(
        "insert into rate_limits (user_id, window_start, count)
         values ($1, date_trunc('minute', now()) + $2::int * interval '1 minute', $3)",
    )
    .bind(Uuid::parse_str(USER_A).unwrap())
    .bind(offset_minutes)
    .bind(count)
    .execute(pool)
    .await
    .unwrap();
}

async fn window_count(pool: &PgPool) -> i32 {
    sqlx::query_scalar("select count from rate_limits where user_id = $1")
        .bind(Uuid::parse_str(USER_A).unwrap())
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn create_category(client: &Client, name: &str) -> (StatusCode, HeaderMap, Value) {
    client
        .send(
            Method::POST,
            "/categories",
            Some(&client.token_a),
            Some(json!({ "name": name })),
        )
        .await
}

#[sqlx::test(migrations = "./migrations")]
async fn allows_thirty_writes_then_refuses(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    avoid_window_rollover(&pool).await;
    set_window(&pool, 29, 0).await;

    let (status, _, _) = create_category(&client, "last-one").await;
    assert_eq!(status, StatusCode::CREATED);

    let (status, headers, body) = create_category(&client, "over").await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body["code"], "rate_limited");
    let retry_after: u64 = headers[RETRY_AFTER].to_str().unwrap().parse().unwrap();
    assert!((1..=60).contains(&retry_after));

    // The budget is per user, not per endpoint: another write endpoint is
    // refused as well.
    let missing = Uuid::now_v7();
    let (status, _, body) = client
        .send(
            Method::DELETE,
            &format!("/cards/{missing}"),
            Some(&client.token_a),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(body["code"], "rate_limited");

    // Reads are not limited, and every user has their own budget.
    let (status, _, _) = client
        .send(Method::GET, "/cards", Some(&client.token_a), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    let (status, _, _) = client
        .send(
            Method::POST,
            "/cards",
            Some(&client.token_b),
            Some(json!({ "body": "card" })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);
}

#[sqlx::test(migrations = "./migrations")]
async fn a_new_window_resets_the_count(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    set_window(&pool, 30, -1).await;

    let (status, _, _) = create_category(&client, "next-window").await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(window_count(&pool).await, 1);
}

#[sqlx::test(migrations = "./migrations")]
async fn a_failing_store_refuses_the_write(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    sqlx::query("drop table rate_limits")
        .execute(&pool)
        .await
        .unwrap();

    let (status, _, body) = create_category(&client, "unavailable").await;
    assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(body["code"], "unavailable");
}

#[sqlx::test(migrations = "./migrations")]
async fn an_over_limit_request_skips_body_parsing(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    avoid_window_rollover(&pool).await;
    set_window(&pool, 30, 0).await;

    // Malformed JSON would be a 400 if the body were parsed first.
    let request = Request::builder()
        .method(Method::POST)
        .uri("/cards")
        .header(AUTHORIZATION, format!("Bearer {}", client.token_a))
        .header(CONTENT_TYPE, "application/json")
        .body(Body::from("{"))
        .unwrap();
    let (status, _, body) = client.send_raw(request).await;
    assert_eq!(status, StatusCode::TOO_MANY_REQUESTS);
    assert_eq!(common::json_body(&body)["code"], "rate_limited");
}
