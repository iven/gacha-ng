//! `/me` and Bearer token verification, against a local mock JWKS endpoint.

mod common;

use std::sync::Arc;
use std::sync::atomic::{AtomicUsize, Ordering};

use axum::Json;
use axum::Router;
use axum::body::Body;
use axum::extract::State;
use axum::http::header::{AUTHORIZATION, CACHE_CONTROL, CONTENT_TYPE, WWW_AUTHENTICATE};
use axum::http::{HeaderMap, Method, Request, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::routing::get;
use gacha_server::app;
use jsonwebtoken::jwk::Jwk;
use jsonwebtoken::{Algorithm, EncodingKey, Header, encode, get_current_timestamp};
use serde_json::{Value, json};
use tokio::net::TcpListener;
use tokio::sync::RwLock;

const USER_ID: &str = "8f7f2a2e-9a4e-4a9c-9b0e-2a3c4d5e6f70";
const KID: &str = "test-key";
const SIGNING_KEY_DER: &[u8] = include_bytes!("fixtures/test-signing-key.der");
const JWK_JSON: &str = include_str!("fixtures/test-signing-key.jwk.json");
const RSA_KID: &str = "test-rsa-key";
const RSA_SIGNING_KEY_DER: &[u8] = include_bytes!("fixtures/test-signing-key-rsa.der");
const RSA_JWK_JSON: &str = include_str!("fixtures/test-signing-key-rsa.jwk.json");

fn unauthorized_body() -> Value {
    json!({"code": "unauthorized", "message": "unauthorized"})
}

fn unavailable_body() -> Value {
    json!({"code": "unavailable", "message": "authentication unavailable"})
}

fn signing_key() -> EncodingKey {
    EncodingKey::from_ec_der(SIGNING_KEY_DER)
}

fn rsa_signing_key() -> EncodingKey {
    EncodingKey::from_rsa_der(RSA_SIGNING_KEY_DER)
}

/// The public half of the test key, published under `kid`.
fn jwk_with_kid(kid: &str) -> Jwk {
    let mut jwk: Jwk = serde_json::from_str(JWK_JSON).unwrap();
    jwk.common.key_id = Some(kid.to_owned());
    jwk
}

fn rsa_jwk_with_kid(kid: &str) -> Jwk {
    let mut jwk: Jwk = serde_json::from_str(RSA_JWK_JSON).unwrap();
    jwk.common.key_id = Some(kid.to_owned());
    jwk
}

fn header(kid: Option<&str>) -> Header {
    let mut header = Header::new(Algorithm::ES256);
    header.kid = kid.map(str::to_owned);
    header
}

/// Claims of a valid token for the project at `base_url`.
fn claims(base_url: &str) -> Value {
    let now = get_current_timestamp();
    json!({
        "sub": USER_ID,
        "iss": format!("{base_url}/auth/v1"),
        "aud": "authenticated",
        "role": "authenticated",
        "iat": now,
        "exp": now + 3600,
    })
}

fn token_signed_by(key: &EncodingKey, header: &Header, claims: &Value) -> String {
    encode(header, claims, key).unwrap()
}

fn token_with(header: &Header, claims: &Value) -> String {
    token_signed_by(&signing_key(), header, claims)
}

fn token(base_url: &str) -> String {
    token_with(&header(Some(KID)), &claims(base_url))
}

/// Payload bytes of a token, used to prove the signature is checked.
fn tampered(token: &str) -> String {
    let mut parts: Vec<String> = token.split('.').map(str::to_owned).collect();
    parts[1].replace_range(..1, "A");
    parts.join(".")
}

/// What the mock JWKS endpoint answers.
#[derive(Clone)]
enum Reply {
    Keys(Vec<Jwk>),
    Status(StatusCode),
    Body(String),
    /// Larger than the accepted limit, sent in chunks without a length.
    Oversized,
    /// Larger than the accepted limit, announced by `Content-Length`.
    OversizedSized,
}

/// A local stand-in for `{project}/auth/v1/.well-known/jwks.json`.
struct MockJwks {
    base_url: String,
    hits: Arc<AtomicUsize>,
    reply: Arc<RwLock<Reply>>,
}

impl MockJwks {
    async fn start(reply: Reply) -> Self {
        let hits = Arc::new(AtomicUsize::new(0));
        let reply = Arc::new(RwLock::new(reply));
        let handler_state = MockState {
            hits: Arc::clone(&hits),
            reply: Arc::clone(&reply),
        };
        let router = Router::new()
            .route("/auth/v1/.well-known/jwks.json", get(serve))
            .with_state(handler_state);

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });
        Self {
            base_url: format!("http://{addr}"),
            hits,
            reply,
        }
    }

    async fn set(&self, reply: Reply) {
        *self.reply.write().await = reply;
    }

    fn hits(&self) -> usize {
        self.hits.load(Ordering::SeqCst)
    }
}

#[derive(Clone)]
struct MockState {
    hits: Arc<AtomicUsize>,
    reply: Arc<RwLock<Reply>>,
}

async fn serve(State(state): State<MockState>) -> Response {
    state.hits.fetch_add(1, Ordering::SeqCst);
    match state.reply.read().await.clone() {
        Reply::Keys(keys) => Json(json!({ "keys": keys })).into_response(),
        Reply::Status(status) => status.into_response(),
        Reply::Body(body) => ([(CONTENT_TYPE, "application/json")], body).into_response(),
        Reply::Oversized => {
            let chunks: Vec<Result<String, std::io::Error>> =
                (0..6).map(|_| Ok("x".repeat(100 * 1024))).collect();
            Body::from_stream(tokio_stream::iter(chunks)).into_response()
        }
        Reply::OversizedSized => {
            ([(CONTENT_TYPE, "application/json")], "x".repeat(600 * 1024)).into_response()
        }
    }
}

/// Calls `GET /me`, optionally with an `Authorization` header.
async fn get_me(router: Router, authorization: Option<&str>) -> (StatusCode, HeaderMap, Value) {
    let mut builder = Request::builder().method(Method::GET).uri("/me");
    if let Some(value) = authorization {
        builder = builder.header(AUTHORIZATION, value);
    }
    common::send(router, builder.body(Body::empty()).unwrap()).await
}

fn challenge(headers: &HeaderMap) -> Option<&str> {
    headers
        .get(WWW_AUTHENTICATE)
        .map(|value| value.to_str().unwrap())
}

#[tokio::test]
async fn returns_the_authenticated_user() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));

    let (status, headers, body) =
        get_me(router, Some(&format!("Bearer {}", token(&mock.base_url)))).await;

    assert_eq!(status, StatusCode::OK);
    assert_eq!(body, json!({ "user_id": USER_ID }));
    assert_eq!(headers[CACHE_CONTROL], "no-store");
    assert_eq!(mock.hits(), 1);
}

#[tokio::test]
async fn accepts_rs256_tokens() {
    let mock = MockJwks::start(Reply::Keys(vec![
        jwk_with_kid(KID),
        rsa_jwk_with_kid(RSA_KID),
    ]))
    .await;
    let router = app(common::state(&mock.base_url));

    let mut header = Header::new(Algorithm::RS256);
    header.kid = Some(RSA_KID.to_owned());
    let token = token_signed_by(&rsa_signing_key(), &header, &claims(&mock.base_url));

    let (status, _, body) = get_me(router, Some(&format!("Bearer {token}"))).await;

    assert_eq!(status, StatusCode::OK);
    assert_eq!(body, json!({ "user_id": USER_ID }));
}

#[tokio::test]
async fn accepts_a_lowercase_bearer_scheme() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));

    let (status, _, body) =
        get_me(router, Some(&format!("bearer {}", token(&mock.base_url)))).await;

    assert_eq!(status, StatusCode::OK);
    assert_eq!(body, json!({ "user_id": USER_ID }));
}

#[tokio::test]
async fn rejects_requests_without_bearer_credentials() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));

    for authorization in [None, Some("Basic dXNlcjpwYXNz"), Some("Bearer")] {
        let (status, headers, body) = get_me(router.clone(), authorization).await;
        assert_eq!(status, StatusCode::UNAUTHORIZED, "{authorization:?}");
        assert_eq!(body, unauthorized_body());
        assert_eq!(challenge(&headers), Some("Bearer"), "{authorization:?}");
    }
    assert_eq!(mock.hits(), 0);
}

#[tokio::test]
async fn rejects_bearer_credentials_that_are_not_tokens() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));

    for authorization in ["Bearer ", "Bearer not-a-jwt"] {
        let (status, headers, body) = get_me(router.clone(), Some(authorization)).await;
        assert_eq!(status, StatusCode::UNAUTHORIZED, "{authorization:?}");
        assert_eq!(body, unauthorized_body());
        assert_eq!(
            challenge(&headers),
            Some(r#"Bearer error="invalid_token""#),
            "{authorization:?}"
        );
    }
    assert_eq!(mock.hits(), 0);
}

#[tokio::test]
async fn rejects_tokens_that_fail_validation() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));
    let base_url = &mock.base_url;
    let now = get_current_timestamp();

    let expired = {
        let mut claims = claims(base_url);
        claims["exp"] = json!(now - 120);
        token_with(&header(Some(KID)), &claims)
    };
    let wrong_issuer = {
        let mut claims = claims(base_url);
        claims["iss"] = json!("https://someone-else.invalid/auth/v1");
        token_with(&header(Some(KID)), &claims)
    };
    let wrong_audience = {
        let mut claims = claims(base_url);
        claims["aud"] = json!("anon");
        token_with(&header(Some(KID)), &claims)
    };
    let missing_issuer = {
        let mut claims = claims(base_url);
        claims.as_object_mut().unwrap().remove("iss");
        token_with(&header(Some(KID)), &claims)
    };
    let missing_audience = {
        let mut claims = claims(base_url);
        claims.as_object_mut().unwrap().remove("aud");
        token_with(&header(Some(KID)), &claims)
    };
    let missing_subject = {
        let mut claims = claims(base_url);
        claims.as_object_mut().unwrap().remove("sub");
        token_with(&header(Some(KID)), &claims)
    };
    let missing_expiry = {
        let mut claims = claims(base_url);
        claims.as_object_mut().unwrap().remove("exp");
        token_with(&header(Some(KID)), &claims)
    };

    let cases = [
        ("tampered signature", tampered(&token(base_url))),
        ("expired", expired),
        ("wrong issuer", wrong_issuer),
        ("wrong audience", wrong_audience),
        ("missing issuer", missing_issuer),
        ("missing audience", missing_audience),
        ("missing subject", missing_subject),
        ("missing expiry", missing_expiry),
    ];

    for (name, token) in cases {
        let (status, headers, body) =
            get_me(router.clone(), Some(&format!("Bearer {token}"))).await;
        assert_eq!(status, StatusCode::UNAUTHORIZED, "{name}");
        assert_eq!(body, unauthorized_body(), "{name}");
        assert_eq!(
            challenge(&headers),
            Some(r#"Bearer error="invalid_token""#),
            "{name}"
        );
    }
}

#[tokio::test]
async fn rejects_tokens_before_fetching_keys_when_the_algorithm_is_not_accepted() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));

    let mut header = Header::new(Algorithm::HS256);
    header.kid = Some(KID.to_owned());
    let token = encode(
        &header,
        &claims(&mock.base_url),
        &EncodingKey::from_secret(b"secret").unwrap(),
    )
    .unwrap();

    let (status, headers, body) = get_me(router, Some(&format!("Bearer {token}"))).await;

    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert_eq!(body, unauthorized_body());
    assert_eq!(challenge(&headers), Some(r#"Bearer error="invalid_token""#));
    assert_eq!(
        mock.hits(),
        0,
        "an unaccepted algorithm must not fetch keys"
    );
}

#[tokio::test]
async fn rejects_tokens_without_a_key_id() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));

    let token = token_with(&header(None), &claims(&mock.base_url));
    let (status, _, _) = get_me(router, Some(&format!("Bearer {token}"))).await;

    assert_eq!(status, StatusCode::UNAUTHORIZED);
    assert_eq!(mock.hits(), 0, "a token without kid must not fetch keys");
}

#[tokio::test]
async fn refreshes_the_key_set_when_a_token_names_a_new_key() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));

    let (status, _, _) = get_me(
        router.clone(),
        Some(&format!("Bearer {}", token(&mock.base_url))),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(mock.hits(), 1);

    mock.set(Reply::Keys(vec![
        jwk_with_kid(KID),
        jwk_with_kid("rotated"),
    ]))
    .await;
    let rotated = token_with(&header(Some("rotated")), &claims(&mock.base_url));

    let (status, _, body) = get_me(router, Some(&format!("Bearer {rotated}"))).await;

    assert_eq!(status, StatusCode::OK);
    assert_eq!(body, json!({ "user_id": USER_ID }));
    assert_eq!(mock.hits(), 2);
}

#[tokio::test]
async fn does_not_refetch_a_key_that_stays_unknown() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));
    let unknown = token_with(&header(Some("unknown")), &claims(&mock.base_url));

    for _ in 0..2 {
        let (status, _, _) = get_me(router.clone(), Some(&format!("Bearer {unknown}"))).await;
        assert_eq!(status, StatusCode::UNAUTHORIZED);
    }

    assert_eq!(
        mock.hits(),
        1,
        "the second request is served by the cooldown"
    );
}

#[tokio::test]
async fn backs_off_after_a_failed_fetch() {
    let mock = MockJwks::start(Reply::Status(StatusCode::INTERNAL_SERVER_ERROR)).await;
    let router = app(common::state(&mock.base_url));
    let token = token(&mock.base_url);

    for _ in 0..2 {
        let (status, headers, body) =
            get_me(router.clone(), Some(&format!("Bearer {token}"))).await;
        assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
        assert_eq!(body, unavailable_body());
        assert_eq!(challenge(&headers), None);
    }

    assert_eq!(
        mock.hits(),
        1,
        "the second request is served by the backoff"
    );
}

#[tokio::test]
async fn reports_unavailable_for_broken_key_responses() {
    let hs256 = {
        let mut jwk = Jwk::from_encoding_key(
            &EncodingKey::from_secret(b"secret").unwrap(),
            Algorithm::HS256,
        )
        .unwrap();
        jwk.common.key_id = Some(KID.to_owned());
        jwk
    };
    let replies = [
        (
            "server error",
            Reply::Status(StatusCode::INTERNAL_SERVER_ERROR),
        ),
        ("not JSON", Reply::Body("not json".to_owned())),
        ("empty key set", Reply::Keys(Vec::new())),
        ("only symmetric keys", Reply::Keys(vec![hs256])),
        ("oversized key set", Reply::Oversized),
        ("oversized key set with a length", Reply::OversizedSized),
    ];

    for (name, reply) in replies {
        let mock = MockJwks::start(reply).await;
        let router = app(common::state(&mock.base_url));
        let token = token(&mock.base_url);

        let (status, headers, body) = get_me(router, Some(&format!("Bearer {token}"))).await;

        assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE, "{name}");
        assert_eq!(body, unavailable_body(), "{name}");
        assert_eq!(challenge(&headers), None, "{name}");
        assert_eq!(mock.hits(), 1, "{name}");
    }
}

#[tokio::test]
async fn reports_unavailable_when_the_key_endpoint_is_unreachable() {
    let base_url = "http://127.0.0.1:1";
    let router = app(common::state(base_url));

    let (status, _, body) = get_me(router, Some(&format!("Bearer {}", token(base_url)))).await;

    assert_eq!(status, StatusCode::SERVICE_UNAVAILABLE);
    assert_eq!(body, unavailable_body());
}

#[tokio::test]
async fn concurrent_first_requests_share_one_fetch() {
    let mock = MockJwks::start(Reply::Keys(vec![jwk_with_kid(KID)])).await;
    let router = app(common::state(&mock.base_url));
    let token = token(&mock.base_url);

    let mut tasks = Vec::new();
    for _ in 0..8 {
        let router = router.clone();
        let authorization = format!("Bearer {token}");
        tasks.push(tokio::spawn(async move {
            get_me(router, Some(&authorization)).await.0
        }));
    }
    for task in tasks {
        assert_eq!(task.await.unwrap(), StatusCode::OK);
    }

    assert_eq!(mock.hits(), 1);
}
