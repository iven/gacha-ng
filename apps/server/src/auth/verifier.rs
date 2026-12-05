//! Verification of Supabase Auth access tokens.

use std::time::Duration;

use jsonwebtoken::crypto::CryptoProvider;
use jsonwebtoken::{Algorithm, Validation, decode, decode_header};
use reqwest::Client;
use serde::Deserialize;

use tracing::debug;

use super::jwks::JwksCache;

/// Every JWKS request must finish within this time.
const FETCH_TIMEOUT: Duration = Duration::from_secs(5);
/// Supabase Auth puts every API under this path.
const AUTH_PATH: &str = "auth/v1";
/// Audience of user access tokens.
const AUDIENCE: &str = "authenticated";

/// Token claims the server relies on. The rest are validated by
/// [`Validation`] without being deserialized.
#[derive(Deserialize)]
pub(crate) struct Claims {
    pub(crate) sub: String,
}

/// Why a token was rejected.
#[derive(Debug)]
pub(crate) enum AuthError {
    /// The token is malformed, signed by the wrong key, or fails validation.
    Invalid,
    /// Signing keys could not be fetched, so the token could not be checked.
    Unavailable,
}

/// Verifies Supabase Auth access tokens against the project's JWKS.
///
/// Cloning shares the key cache.
#[derive(Clone)]
pub struct JwtVerifier {
    keys: JwksCache,
    es256: Validation,
    rs256: Validation,
}

impl JwtVerifier {
    /// Builds a verifier for the Supabase project at `base_url`, for example
    /// `https://project.supabase.co`. No network request is made.
    pub fn new(base_url: &str) -> Result<Self, Box<dyn std::error::Error + Send + Sync>> {
        // Fails at startup rather than at the first request if no crypto
        // backend was compiled in.
        if CryptoProvider::try_get_default().is_none() {
            return Err("no JWT crypto provider is installed".into());
        }

        let base_url = base_url.trim_end_matches('/');
        let issuer = format!("{base_url}/{AUTH_PATH}");
        let client = Client::builder().timeout(FETCH_TIMEOUT).build()?;

        Ok(Self {
            keys: JwksCache::new(client, format!("{issuer}/.well-known/jwks.json")),
            es256: validation(Algorithm::ES256, &issuer),
            rs256: validation(Algorithm::RS256, &issuer),
        })
    }

    /// Accepts the two asymmetric algorithms Supabase recommends. A validation
    /// can only hold one algorithm family, so each has its own.
    fn validation(&self, algorithm: Algorithm) -> Option<&Validation> {
        match algorithm {
            Algorithm::ES256 => Some(&self.es256),
            Algorithm::RS256 => Some(&self.rs256),
            _ => None,
        }
    }

    /// Checks the token's signature and claims and returns its subject.
    pub(crate) async fn verify(&self, token: &str) -> Result<Claims, AuthError> {
        let header = decode_header(token).map_err(|error| {
            debug!(error = %error, "rejected token header");
            AuthError::Invalid
        })?;
        // Reject unaccepted algorithms before touching the cache: an HS256
        // token must not trigger a key fetch.
        let validation = self.validation(header.alg).ok_or(AuthError::Invalid)?;
        let kid = header.kid.as_deref().ok_or(AuthError::Invalid)?;
        let key = self.keys.key_for(kid).await?;
        decode::<Claims>(token, &key, validation)
            .map(|data| data.claims)
            .map_err(|error| {
                debug!(kind = ?error.kind(), "rejected token");
                AuthError::Invalid
            })
    }
}

fn validation(algorithm: Algorithm, issuer: &str) -> Validation {
    let mut validation = Validation::new(algorithm);
    validation.set_audience(&[AUDIENCE]);
    validation.set_issuer(&[issuer]);
    validation.set_required_spec_claims(&["exp", "iss", "aud", "sub"]);
    validation
}
