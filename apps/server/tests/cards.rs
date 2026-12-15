#![cfg(feature = "db-tests")]

//! Card endpoints against a real database.

mod common;

use axum::body::Body;
use axum::http::header::{AUTHORIZATION, CONTENT_TYPE, LOCATION};
use axum::http::{Method, Request, StatusCode};
use chrono::SubsecRound;
use common::client::Client;
use serde_json::{Value, json};
use sqlx::PgPool;

async fn create_card(client: &Client, token: &str, body: &str, category: Option<&str>) -> Value {
    let mut payload = json!({ "body": body });
    if let Some(category) = category {
        payload["category"] = json!(category);
    }
    let (status, _, card) = client
        .send(Method::POST, "/cards", Some(token), Some(payload))
        .await;
    assert_eq!(status, StatusCode::CREATED);
    card
}

#[sqlx::test(migrations = "./migrations")]
async fn crud_round_trip(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    let (status, headers, card) = client
        .send(
            Method::POST,
            "/cards",
            Some(token),
            Some(json!({ "body": "first card" })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(card["body"], "first card");
    assert_eq!(card["category"], "Uncategorized");
    let id = card["id"].as_str().unwrap().to_owned();
    assert_eq!(headers[LOCATION], format!("/cards/{id}"));

    let (status, _, fetched) = client
        .send(Method::GET, &format!("/cards/{id}"), Some(token), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(fetched["id"], id.as_str());

    let (status, _, updated) = client
        .send(
            Method::PATCH,
            &format!("/cards/{id}"),
            Some(token),
            Some(json!({ "body": "edited" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(updated["body"], "edited");
    assert_eq!(updated["category"], "Uncategorized");

    let (status, _, page) = client.send(Method::GET, "/cards", Some(token), None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page["total"], 1);
    assert_eq!(page["items"].as_array().unwrap().len(), 1);

    let (status, _, body) = client
        .request(Method::DELETE, &format!("/cards/{id}"), Some(token), None)
        .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    assert!(body.is_empty());

    let (status, _, _) = client
        .send(Method::GET, &format!("/cards/{id}"), Some(token), None)
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[sqlx::test(migrations = "./migrations")]
async fn cards_are_isolated_between_users(pool: PgPool) {
    let client = Client::start(pool).await;
    let card = create_card(&client, &client.token_a, "private", None).await;
    let id = card["id"].as_str().unwrap();
    let (status, _, _) = client
        .send(
            Method::POST,
            "/categories",
            Some(&client.token_a),
            Some(json!({ "name": "Words" })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);

    let (status, _, _) = client
        .send(
            Method::GET,
            &format!("/cards/{id}"),
            Some(&client.token_b),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let (status, _, _) = client
        .send(
            Method::PATCH,
            &format!("/cards/{id}"),
            Some(&client.token_b),
            Some(json!({ "body": "stolen" })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let (status, _, _) = client
        .send(
            Method::POST,
            "/cards",
            Some(&client.token_b),
            Some(json!({ "body": "card", "category": "Words" })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let (status, _, _) = client
        .send(
            Method::PATCH,
            "/categories/Words",
            Some(&client.token_b),
            Some(json!({ "name": "Terms" })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let (status, _, page) = client
        .send(Method::GET, "/cards", Some(&client.token_b), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page["total"], 0);

    let (status, _, _) = client
        .request(
            Method::DELETE,
            &format!("/cards/{id}"),
            Some(&client.token_b),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[sqlx::test(migrations = "./migrations")]
async fn patch_without_changes_keeps_updated_at(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    let card = create_card(&client, token, "same", None).await;
    let id = card["id"].as_str().unwrap();

    let (status, _, updated) = client
        .send(
            Method::PATCH,
            &format!("/cards/{id}"),
            Some(token),
            Some(json!({ "body": "same" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(updated["updated_at"], card["updated_at"]);
}

#[sqlx::test(migrations = "./migrations")]
async fn patch_without_fields_is_rejected(pool: PgPool) {
    let client = Client::start(pool).await;
    let card = create_card(&client, &client.token_a, "card", None).await;
    let id = card["id"].as_str().unwrap();

    let (status, _, body) = client
        .send(
            Method::PATCH,
            &format!("/cards/{id}"),
            Some(&client.token_a),
            Some(json!({})),
        )
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["code"], "unprocessable_entity");
}

#[sqlx::test(migrations = "./migrations")]
async fn default_category_is_created_once(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    let first = create_card(&client, token, "one", None).await;
    let second = create_card(&client, token, "two", Some("uncategorized")).await;
    assert_eq!(first["category"], "Uncategorized");
    assert_eq!(second["category"], "Uncategorized");

    let (status, _, categories) = client
        .send(Method::GET, "/categories", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(categories, json!(["Uncategorized"]));
}

#[sqlx::test(migrations = "./migrations")]
async fn list_filters_by_category_and_paginates(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    let (status, _, _) = client
        .send(
            Method::POST,
            "/categories",
            Some(token),
            Some(json!({ "name": "Words" })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);

    for body in ["one", "two", "three"] {
        create_card(&client, token, body, Some("Words")).await;
    }
    create_card(&client, token, "other", None).await;

    let (status, _, page) = client
        .send(
            Method::GET,
            "/cards?category=Words&limit=2",
            Some(token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page["total"], 3);
    let items = page["items"].as_array().unwrap();
    assert_eq!(items.len(), 2);
    assert!(items.iter().all(|item| item["category"] == "Words"));

    let (status, _, page) = client
        .send(
            Method::GET,
            "/cards?category=Words&limit=2&offset=2",
            Some(token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page["total"], 3);
    assert_eq!(page["items"].as_array().unwrap().len(), 1);

    let (status, _, page) = client
        .send(Method::GET, "/cards?limit=5&offset=10", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page["total"], 4);
    assert_eq!(page["items"], json!([]));
}

#[sqlx::test(migrations = "./migrations")]
async fn list_returns_newest_first(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    let first = create_card(&client, token, "first", None).await;
    let second = create_card(&client, token, "second", None).await;
    let third = create_card(&client, token, "third", None).await;

    // Editing the middle card must move it to the front.
    let (status, _, _) = client
        .send(
            Method::PATCH,
            &format!("/cards/{}", second["id"].as_str().unwrap()),
            Some(token),
            Some(json!({ "body": "second edited" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);

    let (status, _, page) = client.send(Method::GET, "/cards", Some(token), None).await;
    assert_eq!(status, StatusCode::OK);
    let items = page["items"].as_array().unwrap();
    let ids: Vec<&str> = items
        .iter()
        .map(|item| item["id"].as_str().unwrap())
        .collect();
    assert_eq!(
        ids,
        [
            second["id"].as_str().unwrap(),
            third["id"].as_str().unwrap(),
            first["id"].as_str().unwrap(),
        ]
    );
}

#[sqlx::test(migrations = "./migrations")]
async fn patch_moves_a_card_to_another_category(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    let (status, _, _) = client
        .send(
            Method::POST,
            "/categories",
            Some(token),
            Some(json!({ "name": "Words" })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);
    let card = create_card(&client, token, "card", None).await;

    let (status, _, moved) = client
        .send(
            Method::PATCH,
            &format!("/cards/{}", card["id"].as_str().unwrap()),
            Some(token),
            Some(json!({ "category": "Words" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(moved["category"], "Words");

    let (status, _, page) = client
        .send(Method::GET, "/cards?category=Words", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page["total"], 1);
    assert_eq!(page["items"][0]["id"], card["id"]);
}

#[sqlx::test(migrations = "./migrations")]
async fn category_lookups_ignore_case(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    let (status, _, _) = client
        .send(
            Method::POST,
            "/categories",
            Some(token),
            Some(json!({ "name": "Words" })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);
    create_card(&client, token, "card", Some("Words")).await;

    // Reading by another case finds the cards and reports the stored spelling.
    for category in ["words", "WORDS"] {
        let (status, _, page) = client
            .send(
                Method::GET,
                &format!("/cards?category={category}"),
                Some(token),
                None,
            )
            .await;
        assert_eq!(status, StatusCode::OK, "{category}");
        assert_eq!(page["total"], 1, "{category}");
        assert_eq!(page["items"][0]["category"], "Words", "{category}");
    }

    // Writing by another case stores the spelling that already exists.
    let card = create_card(&client, token, "another", Some("words")).await;
    assert_eq!(card["category"], "Words");
}

#[sqlx::test(migrations = "./migrations")]
async fn empty_query_values_are_absent(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    create_card(&client, token, "card", None).await;

    let (status, _, page) = client
        .send(
            Method::GET,
            "/cards?category=&limit=&offset=",
            Some(token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(page["total"], 1);
}

#[sqlx::test(migrations = "./migrations")]
async fn empty_bodies_are_allowed(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    let card = create_card(&client, token, "", None).await;
    assert_eq!(card["body"], "");

    let (status, _, updated) = client
        .send(
            Method::PATCH,
            &format!("/cards/{}", card["id"].as_str().unwrap()),
            Some(token),
            Some(json!({ "body": "" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(updated["body"], "");
}

#[sqlx::test(migrations = "./migrations")]
async fn bodies_at_the_limit_are_accepted(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    let body = "字".repeat(1024);

    let (status, _, card) = client
        .send(
            Method::POST,
            "/cards",
            Some(token),
            Some(json!({ "body": &body })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(card["body"], body);

    let (status, _, updated) = client
        .send(
            Method::PATCH,
            &format!("/cards/{}", card["id"].as_str().unwrap()),
            Some(token),
            Some(json!({ "body": &body })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(updated["body"], body);
}

#[sqlx::test(migrations = "./migrations")]
async fn bodies_over_the_limit_are_rejected(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    let body = "字".repeat(1025);

    let (status, _, error) = client
        .send(
            Method::POST,
            "/cards",
            Some(token),
            Some(json!({ "body": &body })),
        )
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(error["code"], "unprocessable_entity");

    let card = create_card(&client, token, "card", None).await;
    let (status, _, error) = client
        .send(
            Method::PATCH,
            &format!("/cards/{}", card["id"].as_str().unwrap()),
            Some(token),
            Some(json!({ "body": &body })),
        )
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(error["code"], "unprocessable_entity");
}

#[sqlx::test(migrations = "./migrations")]
async fn create_with_unknown_category_is_not_found(pool: PgPool) {
    let client = Client::start(pool).await;
    let (status, _, body) = client
        .send(
            Method::POST,
            "/cards",
            Some(&client.token_a),
            Some(json!({ "body": "card", "category": "Missing" })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
    assert_eq!(body["code"], "not_found");
}

#[sqlx::test(migrations = "./migrations")]
async fn patch_to_unknown_category_is_not_found(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    let card = create_card(&client, token, "card", None).await;

    let (status, _, _) = client
        .send(
            Method::PATCH,
            &format!("/cards/{}", card["id"].as_str().unwrap()),
            Some(token),
            Some(json!({ "category": "Missing" })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[sqlx::test(migrations = "./migrations")]
async fn rejects_invalid_requests(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    let (status, _, body) = client.send(Method::GET, "/cards", None, None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert_eq!(body["code"], "unauthorized");

    let (status, _, body) = client
        .send(Method::GET, "/cards?limit=abc", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["code"], "unprocessable_entity");

    let (status, _, body) = client
        .send(Method::GET, "/cards/not-a-uuid", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["code"], "unprocessable_entity");

    let (status, _, body) = client
        .send(Method::GET, "/cards/%FF", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["code"], "unprocessable_entity");

    let (status, _, body) = client
        .send(Method::POST, "/cards", Some(token), Some(json!({})))
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["code"], "unprocessable_entity");

    let (status, _, body) = client
        .request(Method::POST, "/cards", Some(token), None)
        .await;
    let body = common::json_body(&body);
    assert_eq!(status, StatusCode::UNSUPPORTED_MEDIA_TYPE);
    assert_eq!(body["code"], "unsupported_media_type");

    let request = Request::builder()
        .method(Method::POST)
        .uri("/cards")
        .header(AUTHORIZATION, format!("Bearer {token}"))
        .header(CONTENT_TYPE, "application/json")
        .body(Body::from("{"))
        .unwrap();
    let (status, _, body) = client.send_raw(request).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(common::json_body(&body)["code"], "bad_request");
}

#[sqlx::test(migrations = "./migrations")]
async fn rejects_oversized_bodies(pool: PgPool) {
    let client = Client::start(pool).await;
    let payload = json!({ "body": "x".repeat(70 * 1024) });

    let (status, _, body) = client
        .send(Method::POST, "/cards", Some(&client.token_a), Some(payload))
        .await;
    assert_eq!(status, StatusCode::PAYLOAD_TOO_LARGE);
    assert_eq!(body["code"], "payload_too_large");
}

/// The scheduling state of one card, as the seen test reads it.
#[derive(sqlx::FromRow)]
struct CardSchedule {
    last_seen: Option<chrono::DateTime<chrono::Utc>>,
    due: Option<chrono::DateTime<chrono::Utc>>,
    stability: Option<f32>,
    updated_at: chrono::DateTime<chrono::Utc>,
}

#[sqlx::test(migrations = "./migrations")]
async fn seen_records_the_card_without_touching_its_schedule(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let token = &client.token_a;
    let card = create_card(&client, token, "card", None).await;
    let id = card["id"].as_str().unwrap().to_owned();
    let (updated_at,): (chrono::DateTime<chrono::Utc>,) =
        sqlx::query_as("select updated_at from cards where id = $1::uuid")
            .bind(&id)
            .fetch_one(&pool)
            .await
            .unwrap();

    let (status, _, body) = client
        .request(
            Method::POST,
            &format!("/cards/{id}/seen"),
            Some(token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    assert!(body.is_empty());

    let row: CardSchedule = sqlx::query_as(
        "select last_seen, due, stability, updated_at from cards where id = $1::uuid",
    )
    .bind(&id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert!(row.last_seen.is_some());
    assert_eq!(row.due, None);
    assert_eq!(row.stability, None);
    assert_eq!(row.updated_at, updated_at);

    // A repeated call never moves `last_seen` backwards.
    let ahead = (chrono::Utc::now() + chrono::Duration::hours(1)).trunc_subsecs(6);
    sqlx::query("update cards set last_seen = $2 where id = $1::uuid")
        .bind(&id)
        .bind(ahead)
        .execute(&pool)
        .await
        .unwrap();
    let (status, _, _) = client
        .request(
            Method::POST,
            &format!("/cards/{id}/seen"),
            Some(token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    let last_seen: Option<chrono::DateTime<chrono::Utc>> =
        sqlx::query_scalar("select last_seen from cards where id = $1::uuid")
            .bind(&id)
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(last_seen, Some(ahead));

    let (status, _, _) = client
        .request(
            Method::POST,
            &format!("/cards/{id}/seen"),
            Some(&client.token_b),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let (status, _, _) = client
        .request(Method::POST, "/cards/not-a-uuid/seen", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);

    let (status, _, _) = client
        .request(Method::POST, &format!("/cards/{id}/seen"), None, None)
        .await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);

    let (status, _, _) = client
        .request(Method::DELETE, &format!("/cards/{id}"), Some(token), None)
        .await;
    assert_eq!(status, StatusCode::NO_CONTENT);

    let (status, _, _) = client
        .request(
            Method::POST,
            &format!("/cards/{id}/seen"),
            Some(token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}
