#![cfg(feature = "db-tests")]

//! Review queue and review endpoints against a real database.

mod common;

use axum::http::{Method, StatusCode};
use chrono::{DateTime, Duration, SecondsFormat, Utc};
use common::client::Client;
use serde_json::{Value, json};
use sqlx::PgPool;
use uuid::Uuid;

async fn create_card(client: &Client, body: &str) -> String {
    let (status, _, card) = client
        .send(
            Method::POST,
            "/cards",
            Some(&client.token_a),
            Some(json!({ "body": body })),
        )
        .await;
    assert_eq!(status, StatusCode::CREATED);
    card["id"].as_str().unwrap().to_owned()
}

async fn queue(client: &Client, limit: Option<&str>) -> (StatusCode, Value) {
    let uri = match limit {
        Some(limit) => format!("/reviews/queue?limit={limit}"),
        None => "/reviews/queue".to_owned(),
    };
    let (status, _, body) = client
        .send(Method::GET, &uri, Some(&client.token_a), None)
        .await;
    (status, body)
}

async fn review(
    client: &Client,
    id: &str,
    review_id: &str,
    rating: i16,
    reviewed_at: &str,
) -> (StatusCode, Value) {
    let (status, _, body) = client
        .send(
            Method::POST,
            &format!("/cards/{id}/reviews"),
            Some(&client.token_a),
            Some(json!({
                "review_id": review_id,
                "rating": rating,
                "reviewed_at": reviewed_at,
            })),
        )
        .await;
    (status, body)
}

fn rfc3339(at: DateTime<Utc>) -> String {
    at.to_rfc3339_opts(SecondsFormat::Millis, true)
}

fn queued_ids(body: &Value) -> Vec<String> {
    body["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|item| item["id"].as_str().unwrap().to_owned())
        .collect()
}

/// Gives a card the schedule a review would have left, without going through
/// the review endpoint.
async fn set_schedule(pool: &PgPool, id: &str, due: &str, last_seen: &str) {
    sqlx::query(
        "update cards
         set due = now() + $2::interval,
             stability = 3.0, difficulty = 5.0, stability_fast = 1.0,
             last_reviewed_at = now() - interval '1 day',
             last_seen = now() + $3::interval
         where id = $1::uuid",
    )
    .bind(id)
    .bind(due)
    .bind(last_seen)
    .execute(pool)
    .await
    .unwrap();
}

async fn due_of(pool: &PgPool, id: &str) -> Option<DateTime<Utc>> {
    sqlx::query_scalar("select due from cards where id = $1::uuid")
        .bind(id)
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn last_seen_of(pool: &PgPool, id: &str) -> Option<DateTime<Utc>> {
    sqlx::query_scalar("select last_seen from cards where id = $1::uuid")
        .bind(id)
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn last_reviewed_at_of(pool: &PgPool, id: &str) -> Option<DateTime<Utc>> {
    sqlx::query_scalar("select last_reviewed_at from cards where id = $1::uuid")
        .bind(id)
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn review_event_count(pool: &PgPool, card_id: &str) -> i64 {
    sqlx::query_scalar("select count(*) from card_reviews where card_id = $1::uuid")
        .bind(card_id)
        .fetch_one(pool)
        .await
        .unwrap()
}

#[sqlx::test(migrations = "./migrations")]
async fn queue_returns_new_cards_without_writing_anything(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let first = create_card(&client, "first").await;
    let second = create_card(&client, "second").await;

    let (status, body) = queue(&client, None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(queued_ids(&body), [first.clone(), second.clone()]);
    assert_eq!(body["total"], 2);
    assert_eq!(body["due"], 2);
    assert_eq!(body["new"], 2);
    assert!(body["items"][0]["due"].is_null());
    assert_eq!(body["items"][0]["is_due"], true);
    assert_eq!(body["items"][0]["body"], "first");
    assert_eq!(body["items"][0]["category"], "Uncategorized");

    // A queue response is not evidence that the user looked at the card.
    assert_eq!(last_seen_of(&pool, &first).await, None);
    assert_eq!(due_of(&pool, &first).await, None);
}

#[sqlx::test(migrations = "./migrations")]
async fn queue_limit_is_validated_and_does_not_change_the_counts(pool: PgPool) {
    let client = Client::start(pool).await;
    for body in ["a", "b", "c"] {
        create_card(&client, body).await;
    }

    for limit in ["0", "201", "many"] {
        let (status, _) = queue(&client, Some(limit)).await;
        assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{limit}");
    }

    let (status, body) = queue(&client, Some("1")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(queued_ids(&body).len(), 1);
    assert_eq!(body["total"], 3);
    assert_eq!(body["due"], 3);
    assert_eq!(body["new"], 3);
}

#[sqlx::test(migrations = "./migrations")]
async fn queue_orders_the_due_set_by_retrievability(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let new_card = create_card(&client, "never reviewed").await;
    let old = create_card(&client, "seen long ago").await;
    let recent = create_card(&client, "seen recently").await;
    set_schedule(&pool, &old, "-1 day", "-10 days").await;
    set_schedule(&pool, &recent, "-1 day", "-1 hour").await;

    let (status, body) = queue(&client, None).await;
    assert_eq!(status, StatusCode::OK);
    // The unreviewed card is always at r = 0, then the lower retrievability
    // comes first.
    assert_eq!(queued_ids(&body), [new_card, old, recent]);
}

#[sqlx::test(migrations = "./migrations")]
async fn queue_falls_back_to_the_cards_waited_longest(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let waiting = create_card(&client, "waiting").await;
    let fresh = create_card(&client, "fresh").await;
    set_schedule(&pool, &waiting, "+1 day", "-10 days").await;
    set_schedule(&pool, &fresh, "+1 day", "-1 hour").await;

    let (status, body) = queue(&client, None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["due"], 0);
    assert_eq!(body["items"][0]["is_due"], false);
    assert_eq!(queued_ids(&body), [waiting.clone(), fresh.clone()]);

    // Marking the waiting card as seen puts it behind the other card.
    let (status, _, raw) = client
        .request(
            Method::POST,
            &format!("/cards/{waiting}/seen"),
            Some(&client.token_a),
            None,
        )
        .await;
    assert_eq!(status, StatusCode::NO_CONTENT);
    assert!(raw.is_empty());

    let (status, body) = queue(&client, None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(queued_ids(&body), [fresh, waiting]);
}

#[sqlx::test(migrations = "./migrations")]
async fn queue_appends_the_fallback_after_the_due_cards(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let due = create_card(&client, "due").await;
    let waiting = create_card(&client, "waiting").await;
    let fresh = create_card(&client, "fresh").await;
    set_schedule(&pool, &due, "-1 day", "-2 days").await;
    set_schedule(&pool, &waiting, "+1 day", "-10 days").await;
    set_schedule(&pool, &fresh, "+1 day", "-1 hour").await;

    let (status, body) = queue(&client, Some("3")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(body["due"], 1);
    assert_eq!(queued_ids(&body), [due.clone(), waiting, fresh]);
    assert_eq!(body["items"][0]["is_due"], true);
    assert_eq!(body["items"][1]["is_due"], false);
    assert_eq!(body["items"][2]["is_due"], false);

    // A page filled by the due cards does not read the fallback.
    let (status, body) = queue(&client, Some("1")).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(queued_ids(&body), [due]);
}

#[sqlx::test(migrations = "./migrations")]
async fn queue_needs_authentication(pool: PgPool) {
    let client = Client::start(pool).await;
    let (status, _, _) = client.send(Method::GET, "/reviews/queue", None, None).await;
    assert_eq!(status, StatusCode::UNAUTHORIZED);
}

#[sqlx::test(migrations = "./migrations")]
async fn review_of_a_new_card_schedules_it(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let card = create_card(&client, "card").await;
    let reviewed_at = Utc::now();

    let (_, before) = queue(&client, None).await;
    assert_eq!(before["new"], 1);

    let review_id = Uuid::now_v7().to_string();
    let (status, scheduled) = review(&client, &card, &review_id, 3, &rfc3339(reviewed_at)).await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(scheduled["id"], card.as_str());
    assert_eq!(scheduled["is_due"], false);
    assert!(scheduled["due"].as_str().is_some());
    assert!(last_seen_of(&pool, &card).await.is_some());
    assert!(last_reviewed_at_of(&pool, &card).await.is_some());

    // The card leaves the due set; with nothing due the queue falls back to the
    // non-due cards, where it is no longer due.
    let (_, after) = queue(&client, None).await;
    assert_eq!(after["total"], 1);
    assert_eq!(after["due"], 0);
    assert_eq!(after["new"], 0);
    assert_eq!(queued_ids(&after).as_slice(), std::slice::from_ref(&card));
    assert_eq!(after["items"][0]["is_due"], false);

    // The same payload is a retry, and it does not schedule the card twice.
    let (status, replay) = review(&client, &card, &review_id, 3, &rfc3339(reviewed_at)).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(replay["due"], scheduled["due"]);
    assert_eq!(review_event_count(&pool, &card).await, 1);

    // Reusing the id for a different review is a conflict.
    let (status, body) = review(&client, &card, &review_id, 4, &rfc3339(reviewed_at)).await;
    assert_eq!(status, StatusCode::CONFLICT);
    assert_eq!(body["code"], "review_conflict");
}

#[sqlx::test(migrations = "./migrations")]
async fn review_tolerates_the_client_clock_within_five_minutes(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let card = create_card(&client, "card").await;
    let created_at: DateTime<Utc> =
        sqlx::query_scalar("select created_at from cards where id = $1::uuid")
            .bind(&card)
            .fetch_one(&pool)
            .await
            .unwrap();

    for early in [
        created_at - Duration::minutes(5) - Duration::seconds(1),
        Utc::now() + Duration::minutes(5) + Duration::seconds(1),
    ] {
        let (status, body) = review(
            &client,
            &card,
            &Uuid::now_v7().to_string(),
            3,
            &rfc3339(early),
        )
        .await;
        assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{early}");
        assert_eq!(body["code"], "unprocessable_entity");
    }

    let (status, _) = review(
        &client,
        &card,
        &Uuid::now_v7().to_string(),
        3,
        &rfc3339(created_at - Duration::minutes(4)),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
}

#[sqlx::test(migrations = "./migrations")]
async fn review_rejects_an_invalid_payload(pool: PgPool) {
    let client = Client::start(pool).await;
    let card = create_card(&client, "card").await;
    let reviewed_at = rfc3339(Utc::now());

    for rating in [0, 5] {
        let (status, _) = review(
            &client,
            &card,
            &Uuid::now_v7().to_string(),
            rating,
            &reviewed_at,
        )
        .await;
        assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY, "{rating}");
    }

    let (status, _) = review(
        &client,
        &card,
        &Uuid::now_v7().to_string(),
        3,
        "2026-12-09T18:00:00",
    )
    .await;
    assert_eq!(status, StatusCode::UNPROCESSABLE_ENTITY);
}

#[sqlx::test(migrations = "./migrations")]
async fn review_of_a_due_card_moves_it_forward(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let card = create_card(&client, "card").await;
    set_schedule(&pool, &card, "-1 day", "-1 day").await;

    let reviewed_at = Utc::now();
    let (status, scheduled) = review(
        &client,
        &card,
        &Uuid::now_v7().to_string(),
        3,
        &rfc3339(reviewed_at),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(scheduled["is_due"], false);
    let due = due_of(&pool, &card).await.unwrap();
    assert!(due > reviewed_at);
    assert!(last_reviewed_at_of(&pool, &card).await.unwrap() >= reviewed_at - Duration::seconds(1));

    let (_, body) = queue(&client, None).await;
    assert_eq!(body["due"], 0);
}

#[sqlx::test(migrations = "./migrations")]
async fn review_before_the_due_date_only_records_the_card_as_seen(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let card = create_card(&client, "card").await;
    set_schedule(&pool, &card, "+3 days", "-1 day").await;
    let due_before = due_of(&pool, &card).await;
    let reviewed_before = last_reviewed_at_of(&pool, &card).await;

    let reviewed_at = Utc::now();
    let (status, scheduled) = review(
        &client,
        &card,
        &Uuid::now_v7().to_string(),
        3,
        &rfc3339(reviewed_at),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(scheduled["is_due"], false);
    assert_eq!(due_of(&pool, &card).await, due_before);
    assert_eq!(last_reviewed_at_of(&pool, &card).await, reviewed_before);
    assert!(last_seen_of(&pool, &card).await.unwrap() >= reviewed_at - Duration::seconds(1));
}

#[sqlx::test(migrations = "./migrations")]
async fn an_event_older_than_the_latest_one_changes_nothing(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let card = create_card(&client, "card").await;

    let applied_at = Utc::now() - Duration::seconds(30);
    let (status, _) = review(
        &client,
        &card,
        &Uuid::now_v7().to_string(),
        3,
        &rfc3339(applied_at),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    let due_after = due_of(&pool, &card).await;
    let seen_after = last_seen_of(&pool, &card).await;

    let earlier = applied_at - Duration::seconds(30);
    let (status, scheduled) = review(
        &client,
        &card,
        &Uuid::now_v7().to_string(),
        1,
        &rfc3339(earlier),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);
    assert_eq!(
        scheduled["due"].as_str().map(str::to_owned),
        due_after.map(rfc3339)
    );
    assert_eq!(due_of(&pool, &card).await, due_after);
    assert_eq!(last_seen_of(&pool, &card).await, seen_after);
    assert_eq!(review_event_count(&pool, &card).await, 2);
}

#[sqlx::test(migrations = "./migrations")]
async fn a_backdated_first_review_schedules_from_its_own_time(pool: PgPool) {
    let client = Client::start(pool.clone()).await;
    let card = create_card(&client, "card").await;
    sqlx::query("update cards set created_at = now() - interval '4 days' where id = $1::uuid")
        .bind(&card)
        .execute(&pool)
        .await
        .unwrap();

    let reviewed_at = Utc::now() - Duration::days(3);
    let (status, _) = review(
        &client,
        &card,
        &Uuid::now_v7().to_string(),
        1,
        &rfc3339(reviewed_at),
    )
    .await;
    assert_eq!(status, StatusCode::CREATED);

    // "Again" on a new card schedules seconds ahead of the review itself, which
    // is three days ago.
    let due = due_of(&pool, &card).await.unwrap();
    assert!(due > reviewed_at);
    assert!(due < Utc::now());
}

#[sqlx::test(migrations = "./migrations")]
async fn review_of_a_missing_or_foreign_card_is_not_found(pool: PgPool) {
    let client = Client::start(pool).await;
    let card = create_card(&client, "card").await;
    let reviewed_at = rfc3339(Utc::now());
    let review_id = Uuid::now_v7().to_string();

    let (status, _, _) = client
        .send(
            Method::POST,
            &format!("/cards/{}/reviews", Uuid::now_v7()),
            Some(&client.token_a),
            Some(json!({
                "review_id": review_id,
                "rating": 3,
                "reviewed_at": reviewed_at,
            })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);

    let (status, _, _) = client
        .send(
            Method::POST,
            &format!("/cards/{card}/reviews"),
            Some(&client.token_b),
            Some(json!({
                "review_id": review_id,
                "rating": 3,
                "reviewed_at": reviewed_at,
            })),
        )
        .await;
    assert_eq!(status, StatusCode::NOT_FOUND);
}
