//! Cache of Supabase Auth signing keys.
//!
//! The public key set changes rarely, so it is fetched on demand and reused.
//! Supabase's edge cache keeps a rotated key set for up to 20 minutes, so the
//! cache must also notice rotated keys itself: it refetches when a token names
//! a key it does not know, and it refetches when the cached set gets old.
//! Failures always fail closed: a token is never verified against a stale or
//! unusable key set.

use std::sync::Arc;
use std::time::{Duration, Instant};

use jsonwebtoken::DecodingKey;
use jsonwebtoken::jwk::{AlgorithmParameters, Jwk, JwkSet, KeyAlgorithm};
use reqwest::Client;
use tokio::sync::RwLock;
use tracing::warn;

use super::verifier::AuthError;

/// How long a fetched key set is reused before the next verification refetches
/// it, matching the documented 10 minute client-side cache.
const DEFAULT_TTL: Duration = Duration::from_secs(600);
/// How long an unknown key id is remembered, so a broken client cannot make
/// every request refetch the key set.
const DEFAULT_MISS_COOLDOWN: Duration = Duration::from_secs(10);
/// How long a failed fetch suppresses further fetches.
const DEFAULT_ERROR_BACKOFF: Duration = Duration::from_secs(5);
/// Upper bound on the key set body; real responses are a few kilobytes.
const MAX_BODY_BYTES: usize = 512 * 1024;

/// Timing knobs, injectable so tests need not wait minutes.
pub(crate) struct Policy {
    pub(crate) ttl: Duration,
    pub(crate) miss_cooldown: Duration,
    pub(crate) error_backoff: Duration,
}

impl Default for Policy {
    fn default() -> Self {
        Self {
            ttl: DEFAULT_TTL,
            miss_cooldown: DEFAULT_MISS_COOLDOWN,
            error_backoff: DEFAULT_ERROR_BACKOFF,
        }
    }
}

#[derive(Default)]
struct CacheState {
    keys: Option<JwkSet>,
    fetched_at: Option<Instant>,
    last_miss: Option<Instant>,
    last_error: Option<Instant>,
}

impl CacheState {
    /// Returns the key for `kid` only when the cached set is still fresh.
    fn fresh_key(&self, kid: &str, ttl: Duration) -> Option<DecodingKey> {
        if !self.fetched_at.is_some_and(|at| at.elapsed() < ttl) {
            return None;
        }
        key_for(self.keys.as_ref()?, kid)
    }
}

/// Signing keys fetched from the project's JWKS endpoint. Cloning shares the
/// cache, so one instance serves every request.
#[derive(Clone)]
pub(crate) struct JwksCache {
    inner: Arc<Inner>,
}

struct Inner {
    client: Client,
    url: String,
    policy: Policy,
    state: RwLock<CacheState>,
}

impl JwksCache {
    pub(crate) fn new(client: Client, url: String) -> Self {
        Self::with_policy(client, url, Policy::default())
    }

    pub(crate) fn with_policy(client: Client, url: String, policy: Policy) -> Self {
        Self {
            inner: Arc::new(Inner {
                client,
                url,
                policy,
                state: RwLock::new(CacheState::default()),
            }),
        }
    }

    /// Returns the verification key for `kid`, refetching the key set when the
    /// cache is stale or does not contain the key.
    pub(crate) async fn key_for(&self, kid: &str) -> Result<DecodingKey, AuthError> {
        if let Some(key) = self
            .inner
            .state
            .read()
            .await
            .fresh_key(kid, self.inner.policy.ttl)
        {
            return Ok(key);
        }
        self.refresh(kid).await
    }

    /// Refetches the key set under the write lock, so concurrent requests share
    /// one fetch.
    async fn refresh(&self, kid: &str) -> Result<DecodingKey, AuthError> {
        let mut state = self.inner.state.write().await;

        // Another request may have refreshed while this one waited.
        if let Some(key) = state.fresh_key(kid, self.inner.policy.ttl) {
            return Ok(key);
        }
        let now = Instant::now();
        if state
            .last_error
            .is_some_and(|at| now.duration_since(at) < self.inner.policy.error_backoff)
        {
            return Err(AuthError::Unavailable);
        }
        if state
            .last_miss
            .is_some_and(|at| now.duration_since(at) < self.inner.policy.miss_cooldown)
        {
            return Err(AuthError::Invalid);
        }

        let fetched = match self.fetch().await {
            Ok(keys) => keys,
            Err(error) => {
                state.last_error = Some(Instant::now());
                warn!(%error, "failed to fetch Supabase Auth signing keys");
                return Err(AuthError::Unavailable);
            }
        };

        let keys = JwkSet {
            keys: fetched.keys.into_iter().filter(is_usable).collect(),
        };
        if keys.keys.is_empty() {
            // An empty set cannot verify anything; keep the old one and report
            // the outage instead of rejecting valid tokens as invalid.
            state.last_error = Some(Instant::now());
            warn!("Supabase Auth returned no usable signing keys");
            return Err(AuthError::Unavailable);
        }

        let key = key_for(&keys, kid);
        state.keys = Some(keys);
        state.fetched_at = Some(Instant::now());
        state.last_error = None;
        match key {
            Some(key) => Ok(key),
            None => {
                state.last_miss = Some(Instant::now());
                Err(AuthError::Invalid)
            }
        }
    }

    async fn fetch(&self) -> Result<JwkSet, Box<dyn std::error::Error + Send + Sync>> {
        let mut response = self.inner.client.get(&self.inner.url).send().await?;
        if !response.status().is_success() {
            return Err(format!("JWKS endpoint returned {}", response.status()).into());
        }
        if response
            .content_length()
            .is_some_and(|len| len > MAX_BODY_BYTES as u64)
        {
            return Err("JWKS response is too large".into());
        }

        let mut body = Vec::new();
        while let Some(chunk) = response.chunk().await? {
            if body.len() + chunk.len() > MAX_BODY_BYTES {
                return Err("JWKS response is too large".into());
            }
            body.extend_from_slice(&chunk);
        }
        Ok(serde_json::from_slice(&body)?)
    }
}

fn key_for(keys: &JwkSet, kid: &str) -> Option<DecodingKey> {
    DecodingKey::try_from(keys.find(kid)?).ok()
}

/// Whether a published key can verify the token algorithms this server accepts.
fn is_usable(jwk: &Jwk) -> bool {
    let asymmetric = matches!(
        jwk.algorithm,
        AlgorithmParameters::EllipticCurve(_) | AlgorithmParameters::RSA(_)
    );
    let algorithm = matches!(
        jwk.common.key_algorithm,
        None | Some(KeyAlgorithm::ES256) | Some(KeyAlgorithm::RS256)
    );
    asymmetric && algorithm
}

#[cfg(test)]
mod tests {
    use std::sync::atomic::{AtomicUsize, Ordering};

    use axum::extract::State;
    use axum::http::StatusCode;
    use axum::response::IntoResponse;
    use axum::routing::get;
    use axum::{Json, Router};
    use serde_json::json;
    use tokio::net::TcpListener;
    use tokio::sync::RwLock;

    use super::*;

    const KID: &str = "test-key";
    const JWK_JSON: &str = include_str!(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/tests/fixtures/test-signing-key.jwk.json"
    ));

    struct Mock {
        url: String,
        hits: Arc<AtomicUsize>,
        healthy: Arc<RwLock<bool>>,
    }

    impl Mock {
        async fn start() -> Self {
            let hits = Arc::new(AtomicUsize::new(0));
            let healthy = Arc::new(RwLock::new(true));
            let state = (Arc::clone(&hits), Arc::clone(&healthy));
            let router = Router::new()
                .route("/auth/v1/.well-known/jwks.json", get(serve))
                .with_state(state);

            let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
            let addr = listener.local_addr().unwrap();
            tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });
            Self {
                url: format!("http://{addr}/auth/v1/.well-known/jwks.json"),
                hits,
                healthy,
            }
        }

        fn hits(&self) -> usize {
            self.hits.load(Ordering::SeqCst)
        }
    }

    async fn serve(
        State((hits, healthy)): State<(Arc<AtomicUsize>, Arc<RwLock<bool>>)>,
    ) -> axum::response::Response {
        hits.fetch_add(1, Ordering::SeqCst);
        if *healthy.read().await {
            let mut jwk: Jwk = serde_json::from_str(JWK_JSON).unwrap();
            jwk.common.key_id = Some(KID.to_owned());
            Json(json!({ "keys": [jwk] })).into_response()
        } else {
            StatusCode::INTERNAL_SERVER_ERROR.into_response()
        }
    }

    #[tokio::test]
    async fn expired_key_set_is_refetched_and_never_served_on_failure() {
        let mock = Mock::start().await;
        let cache = JwksCache::with_policy(
            Client::new(),
            mock.url.clone(),
            Policy {
                ttl: Duration::from_millis(1),
                ..Policy::default()
            },
        );

        assert!(cache.key_for(KID).await.is_ok());
        assert_eq!(mock.hits(), 1);

        tokio::time::sleep(Duration::from_millis(5)).await;
        *mock.healthy.write().await = false;

        assert!(matches!(
            cache.key_for(KID).await,
            Err(AuthError::Unavailable)
        ));
        assert_eq!(mock.hits(), 2, "the stale key set must be refetched");
    }
}
