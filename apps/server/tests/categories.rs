#![cfg(feature = "db-tests")]

//! Category endpoints against a real database.

mod common;

use axum::http::header::LOCATION;
use axum::http::{Method, StatusCode};
use common::client::Client;
use serde_json::{Value, json};
use sqlx::PgPool;

async fn create_category(client: &Client, token: &str, name: &str) -> (StatusCode, Value) {
    let (status, _, body) = client
        .send(
            Method::POST,
            "/categories",
            Some(token),
            Some(json!({ "name": name })),
        )
        .await;
    (status, body)
}

async fn create_card(client: &Client, token: &str, category: &str) -> Value {
    let (status, _, card) = client
        .send(
            Method::POST,
            "/cards",
            Some(token),
            Some(json!({ "body": "card", "category": category })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);
    card
}

async fn categories(client: &Client, token: &str) -> Vec<String> {
    let (status, _, body) = client
        .send(Method::GET, "/categories", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    serde_json::from_value(body).unwrap()
}

#[sqlx::test(migrations = "./migrations")]
async fn category_lifecycle_moves_and_deletes_cards(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    let (status, headers, created) = client
        .send(
            Method::POST,
            "/categories",
            Some(token),
            Some(json!({ "name": "  Words  " })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(created, json!("Words"));
    assert_eq!(headers[LOCATION], "/categories/Words");
    assert_eq!(categories(&client, token).await, ["Uncategorized", "Words"]);

    let card = create_card(&client, token, "Words").await;
    let id = card["id"].as_str().unwrap().to_owned();

    let (status, _, renamed) = client
        .send(
            Method::PATCH,
            "/categories/Words",
            Some(token),
            Some(json!({ "name": "Terms" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(renamed, json!("Terms"));
    assert_eq!(categories(&client, token).await, ["Uncategorized", "Terms"]);

    let (status, _, card) = client
        .send(Method::GET, &format!("/cards/{id}"), Some(token), None)
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(card["category"], "Terms");

    let (status, _, _) = client
        .request(Method::DELETE, "/categories/Terms", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    assert_eq!(categories(&client, token).await, ["Uncategorized"]);

    let (status, _, _) = client
        .send(Method::GET, &format!("/cards/{id}"), Some(token), None)
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[sqlx::test(migrations = "./migrations")]
async fn default_category_is_reserved(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    for name in ["Uncategorized", "uncategorized"] {
        assert_eq!(
            create_category(&client, token, name).await.0,
            StatusCode::CONFLICT,
            "{name}"
        );
    }

    let (status, _, _) = client
        .send(
            Method::PATCH,
            "/categories/Uncategorized",
            Some(token),
            Some(json!({ "name": "Archive" })),
        )
        .await;
    assert_eq!(status, StatusCode::CONFLICT);

    let (status, _, _) = client
        .request(
            Method::DELETE,
            "/categories/Uncategorized",
            Some(token),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::CONFLICT);
}

#[sqlx::test(migrations = "./migrations")]
async fn default_category_sorts_first(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    // AARDVARK sorts before "Uncategorized" and "Zebra" after it.
    for name in ["Aardvark", "Zebra"] {
        assert_eq!(
            create_category(&client, token, name).await.0,
            StatusCode::CREATED
        );
    }
    assert_eq!(
        categories(&client, token).await,
        ["Uncategorized", "Aardvark", "Zebra"]
    );
}

#[sqlx::test(migrations = "./migrations")]
async fn listing_categories_writes_nothing(pool: PgPool) {
    let pool = pool.clone();
    let client = Client::start(pool.clone()).await;

    assert_eq!(
        categories(&client, &client.token_b).await,
        ["Uncategorized"]
    );
    let count: i64 = sqlx::query_scalar("select count(*) from categories where user_id = $1")
        .bind(uuid::Uuid::parse_str(common::client::USER_B).unwrap())
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(count, 0);
}

#[sqlx::test(migrations = "./migrations")]
async fn lookups_ignore_case(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    assert_eq!(
        create_category(&client, token, "Words").await.0,
        StatusCode::CREATED
    );

    // Rename and delete find the category through a differently cased path.
    let (status, _, renamed) = client
        .send(
            Method::PATCH,
            "/categories/words",
            Some(token),
            Some(json!({ "name": "Terms" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(renamed, json!("Terms"));

    let (status, _, _) = client
        .request(Method::DELETE, "/categories/TERMS", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    assert_eq!(categories(&client, token).await, ["Uncategorized"]);
}

#[sqlx::test(migrations = "./migrations")]
async fn renaming_checks_existence_and_reports_the_stored_state(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    // A missing category is not found even when the new name equals it.
    let (status, _, _) = client
        .send(
            Method::PATCH,
            "/categories/Missing",
            Some(token),
            Some(json!({ "name": "Missing" })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    assert_eq!(
        create_category(&client, token, "Words").await.0,
        StatusCode::CREATED
    );

    // A case-only rename through a differently cased path really renames.
    let (status, _, renamed) = client
        .send(
            Method::PATCH,
            "/categories/words",
            Some(token),
            Some(json!({ "name": "words" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(renamed, json!("words"));
    assert_eq!(categories(&client, token).await, ["Uncategorized", "words"]);
}

#[sqlx::test(migrations = "./migrations")]
async fn rename_to_default_is_rejected(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;
    assert_eq!(
        create_category(&client, token, "Words").await.0,
        StatusCode::CREATED
    );

    for name in ["Uncategorized", "uncategorized"] {
        let (status, _, _) = client
            .send(
                Method::PATCH,
                "/categories/Words",
                Some(token),
                Some(json!({ "name": name })),
            )
            .await;
        assert_eq!(status, StatusCode::CONFLICT, "{name}");
    }
}

#[sqlx::test(migrations = "./migrations")]
async fn duplicate_and_missing_categories(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    assert_eq!(
        create_category(&client, token, "Words").await.0,
        StatusCode::CREATED
    );
    assert_eq!(
        create_category(&client, token, "Words").await.0,
        StatusCode::CONFLICT
    );
    assert_eq!(
        create_category(&client, token, "words").await.0,
        StatusCode::CONFLICT
    );

    assert_eq!(
        create_category(&client, token, "Terms").await.0,
        StatusCode::CREATED
    );
    let (status, _, _) = client
        .send(
            Method::PATCH,
            "/categories/Words",
            Some(token),
            Some(json!({ "name": "Terms" })),
        )
        .await;
    assert_eq!(status, StatusCode::CONFLICT);

    let (status, _, renamed) = client
        .send(
            Method::PATCH,
            "/categories/Words",
            Some(token),
            Some(json!({ "name": "Words" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(renamed, json!("Words"));

    let (status, _, _) = client
        .send(
            Method::PATCH,
            "/categories/Missing",
            Some(token),
            Some(json!({ "name": "Other" })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let (status, _, _) = client
        .request(Method::DELETE, "/categories/Missing", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[sqlx::test(migrations = "./migrations")]
async fn categories_are_isolated_between_users(pool: PgPool) {
    let client = Client::start(pool).await;

    assert_eq!(
        create_category(&client, &client.token_a, "Words").await.0,
        StatusCode::CREATED
    );
    assert_eq!(
        categories(&client, &client.token_b).await,
        ["Uncategorized"]
    );

    let (status, _, _) = client
        .request(
            Method::DELETE,
            "/categories/Words",
            Some(&client.token_b),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}

#[sqlx::test(migrations = "./migrations")]
async fn invalid_names_are_rejected(pool: PgPool) {
    let client = Client::start(pool).await;
    let (status, body) = create_category(&client, &client.token_a, "a/b").await;

    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(body["code"], "unprocessable_entity");
}

#[sqlx::test(migrations = "./migrations")]
async fn percent_encoded_names_are_normalized(pool: PgPool) {
    let client = Client::start(pool).await;
    let token = &client.token_a;

    assert_eq!(
        create_category(&client, token, "Caf\u{e9}").await.0,
        StatusCode::CREATED
    );

    // The decomposed form of "Café" must resolve to the stored NFC name.
    let (status, _, renamed) = client
        .send(
            Method::PATCH,
            "/categories/Cafe%CC%81",
            Some(token),
            Some(json!({ "name": "Coffee" })),
        )
        .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(renamed, json!("Coffee"));

    // A space is percent-encoded in the path as well.
    assert_eq!(
        create_category(&client, token, "Two Words").await.0,
        StatusCode::CREATED
    );
    let (status, _, _) = client
        .request(Method::DELETE, "/categories/Two%20Words", Some(token), None)
        .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
}
