//! Gacha server: HTTP application wiring.

pub mod config;
mod db;
mod error;
mod http;

use std::io::IsTerminal;
use std::sync::Arc;

use axum::{Json, Router, routing::get};
use sqlx::PgPool;
use tower_http::trace::{DefaultMakeSpan, DefaultOnResponse, TraceLayer};
use tracing::Level;
use tracing_subscriber::EnvFilter;
use utoipa::OpenApi;
use utoipa_axum::{router::OpenApiRouter, routes};

use crate::config::Config;
use crate::error::AppError;
pub use db::{DbError, connect_options};

#[derive(OpenApi)]
#[openapi(info(title = "Gacha API", version = env!("CARGO_PKG_VERSION")))]
struct ApiDoc;

/// Shared state handed to every handler.
#[derive(Clone)]
pub struct AppState {
    db: PgPool,
}

impl AppState {
    pub fn new(db: PgPool) -> Self {
        Self { db }
    }

    /// Connects the database described by `config` and probes it once.
    pub async fn connect(config: &Config) -> Result<Self, DbError> {
        Ok(Self::new(db::connect(config.database_url()).await?))
    }

    pub(crate) fn db(&self) -> &PgPool {
        &self.db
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
