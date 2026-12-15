//! Gacha server: HTTP application wiring.

mod auth;
mod cards;
pub mod config;
mod db;
mod error;
mod http;
mod rate_limit;

use std::error::Error;
use std::io::IsTerminal;
use std::sync::Arc;

use axum::extract::{DefaultBodyLimit, MatchedPath};
use axum::http::HeaderValue;
use axum::http::header::CACHE_CONTROL;
use axum::{Json, Router, routing::get};
use sqlx::PgPool;
use tower_http::compression::CompressionLayer;
use tower_http::set_header::SetResponseHeaderLayer;
use tower_http::trace::{DefaultOnResponse, TraceLayer};
use tracing::Level;
use tracing_subscriber::EnvFilter;
use utoipa::openapi::{
    Components,
    security::{HttpAuthScheme, HttpBuilder, SecurityScheme},
};
use utoipa::{Modify, OpenApi};
use utoipa_axum::{router::OpenApiRouter, routes};

use crate::cards::Cards;
use crate::config::Config;
use crate::error::AppError;
use crate::rate_limit::RateLimit;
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

/// Largest accepted request body.
const MAX_BODY_BYTES: usize = 64 * 1024;

/// Shared state handed to every handler.
#[derive(Clone)]
pub struct AppState {
    db: PgPool,
    auth: JwtVerifier,
    cards: Cards,
    rate_limit: RateLimit,
}

impl AppState {
    pub fn new(db: PgPool, auth: JwtVerifier) -> Self {
        let cards = Cards::new(db.clone());
        let rate_limit = RateLimit::new(db.clone());
        Self {
            db,
            auth,
            cards,
            rate_limit,
        }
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

    pub(crate) fn cards(&self) -> &Cards {
        &self.cards
    }

    pub(crate) fn rate_limit(&self) -> &RateLimit {
        &self.rate_limit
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
        .routes(routes!(http::cards::list_cards, http::cards::create_card))
        .routes(routes!(
            http::card::get_card,
            http::card::update_card,
            http::card::delete_card
        ))
        .routes(routes!(http::card::seen_card))
        .routes(routes!(http::card::review_card))
        .routes(routes!(
            http::categories::list_categories,
            http::categories::create_category
        ))
        .routes(routes!(
            http::categories::rename_category,
            http::categories::delete_category
        ))
        .routes(routes!(http::reviews::review_queue))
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
        .layer(CompressionLayer::new())
        .layer(axum::middleware::from_fn(http::timeout::timeout))
        .layer(SetResponseHeaderLayer::overriding(
            CACHE_CONTROL,
            HeaderValue::from_static("no-store"),
        ))
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES))
        .layer(
            TraceLayer::new_for_http()
                .make_span_with(|request: &axum::http::Request<axum::body::Body>| {
                    let path = request
                        .extensions()
                        .get::<MatchedPath>()
                        .map_or("unmatched", MatchedPath::as_str);
                    tracing::info_span!(
                        "request",
                        method = %request.method(),
                        path = %path,
                    )
                })
                .on_response(DefaultOnResponse::new().level(Level::INFO)),
        )
        .with_state(state)
}
