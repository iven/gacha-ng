//! Gacha server: HTTP application wiring.

mod auth;
pub mod config;
mod db;
mod error;
mod http;

use std::error::Error;
use std::io::IsTerminal;
use std::sync::Arc;

use axum::{Json, Router, routing::get};
use sqlx::PgPool;
use tower_http::trace::{DefaultMakeSpan, DefaultOnResponse, TraceLayer};
use tracing::Level;
use tracing_subscriber::EnvFilter;
use utoipa::openapi::{
    Components,
    security::{HttpAuthScheme, HttpBuilder, SecurityScheme},
};
use utoipa::{Modify, OpenApi};
use utoipa_axum::{router::OpenApiRouter, routes};

use crate::config::Config;
use crate::error::AppError;
pub use auth::JwtVerifier;
pub use db::{DbError, connect_options};

#[derive(OpenApi)]
#[openapi(
    info(title = "Gacha API", version = env!("CARGO_PKG_VERSION")),
    modifiers(&SecurityAddon)
)]
struct ApiDoc;

/// Documents the Bearer scheme used by authenticated routes.
struct SecurityAddon;

impl Modify for SecurityAddon {
    fn modify(&self, openapi: &mut utoipa::openapi::OpenApi) {
        let components = openapi.components.get_or_insert_with(Components::default);
        components.add_security_scheme(
            "bearer_auth",
            SecurityScheme::Http(
                HttpBuilder::new()
                    .scheme(HttpAuthScheme::Bearer)
                    .bearer_format("JWT")
                    .build(),
            ),
        );
    }
}

/// Shared state handed to every handler.
#[derive(Clone)]
pub struct AppState {
    db: PgPool,
    auth: JwtVerifier,
}

impl AppState {
    pub fn new(db: PgPool, auth: JwtVerifier) -> Self {
        Self { db, auth }
    }

    /// Connects the database described by `config`, probes it once, and builds
    /// the token verifier.
    pub async fn connect(config: &Config) -> Result<Self, Box<dyn Error + Send + Sync>> {
        let auth = JwtVerifier::new(config.supabase_url())?;
        Ok(Self::new(db::connect(config.database_url()).await?, auth))
    }

    pub(crate) fn db(&self) -> &PgPool {
        &self.db
    }

    pub(crate) fn auth(&self) -> &JwtVerifier {
        &self.auth
    }
}

/// Installs the global tracing subscriber.
pub fn init_tracing() {
    tracing_subscriber::fmt()
        .with_ansi(std::io::stdout().is_terminal())
        .with_env_filter(
            EnvFilter::try_from_default_env().unwrap_or_else(|_| EnvFilter::new("info")),
        )
        .init();
}

/// Builds the router serving every endpoint of the API.
pub fn app(state: AppState) -> Router {
    let (router, api) = OpenApiRouter::<AppState>::with_openapi(ApiDoc::openapi())
        .routes(routes!(http::health::healthz))
        .routes(routes!(http::me::me))
        .split_for_parts();
    let api = Arc::new(api);

    router
        .route(
            "/openapi.json",
            get(move || {
                let api = Arc::clone(&api);
                async move { Json(api) }
            }),
        )
        .route("/readyz", get(http::readyz::readyz))
        .fallback(|| async { AppError::NotFound })
        .method_not_allowed_fallback(|| async { AppError::MethodNotAllowed })
        .layer(
            TraceLayer::new_for_http()
                .make_span_with(DefaultMakeSpan::new().level(Level::INFO))
                .on_response(DefaultOnResponse::new().level(Level::INFO)),
        )
        .with_state(state)
}
