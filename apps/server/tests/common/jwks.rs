//! A local stand-in for a Supabase project's JWKS endpoint, plus token minting.

#![allow(dead_code)] // only some test binaries use this module

use axum::Json;
use axum::Router;
use axum::routing::get;
use jsonwebtoken::jwk::Jwk;
use jsonwebtoken::{Algorithm, EncodingKey, Header, encode, get_current_timestamp};
use serde_json::json;
use tokio::net::TcpListener;

const KID: &str = "test-key";
const SIGNING_KEY_DER: &[u8] = include_bytes!("../fixtures/test-signing-key.der");
const JWK_JSON: &str = include_str!("../fixtures/test-signing-key.jwk.json");

/// A running mock endpoint; keep it alive for the duration of the test.
pub struct MockJwks {
    pub base_url: String,
}

impl MockJwks {
    pub async fn start() -> Self {
        let jwk: Jwk = serde_json::from_str(JWK_JSON).expect("fixture is a JWK");
        let mut jwk = jwk;
        jwk.common.key_id = Some(KID.to_owned());

        let keys = json!({ "keys": [jwk] });
        let router = Router::new().route(
            "/auth/v1/.well-known/jwks.json",
            get(move || {
                let keys = keys.clone();
                async move { Json(keys) }
            }),
        );

        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let addr = listener.local_addr().unwrap();
        tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });
        Self {
            base_url: format!("http://{addr}"),
        }
    }
}

/// A valid access token for `sub`, issued by the project at `base_url`.
pub fn token(base_url: &str, sub: &str) -> String {
    let now = get_current_timestamp();
    let claims = json!({
        "sub": sub,
        "iss": format!("{base_url}/auth/v1"),
        "aud": "authenticated",
        "role": "authenticated",
        "iat": now,
        "exp": now + 3600,
    });
    let mut header = Header::new(Algorithm::ES256);
    header.kid = Some(KID.to_owned());
    let key = EncodingKey::from_ec_der(SIGNING_KEY_DER);
    encode(&header, &claims, &key).unwrap()
}
