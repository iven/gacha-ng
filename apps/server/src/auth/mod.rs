//! Supabase Auth token verification.
//!
//! Framing-agnostic: nothing here depends on HTTP routes or on configuration
//! parsing. Routes use the extractor in `http::auth`; startup builds a
//! [`JwtVerifier`].

mod jwks;
mod verifier;

pub(crate) use verifier::AuthError;
pub use verifier::JwtVerifier;
