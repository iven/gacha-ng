//! Gacha server: HTTP application wiring.

pub mod config;
mod error;
mod http;

use std::sync::Arc;

use axum::{Json, Router, routing::get};
use tower_http::trace::{DefaultMakeSpan, DefaultOnResponse, TraceLayer};
use tracing::Level;
use utoipa::OpenApi;
use utoipa_axum::{router::OpenApiRouter, routes};

use crate::error::AppError;

#[derive(OpenApi)]
#[openapi(info(title = "Gacha API", version = env!("CARGO_PKG_VERSION")))]
struct ApiDoc;

/// Builds the router serving every endpoint of the API.
pub fn app() -> Router {
    let (router, api) = OpenApiRouter::with_openapi(ApiDoc::openapi())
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
        .fallback(|| async { AppError::NotFound })
        .method_not_allowed_fallback(|| async { AppError::MethodNotAllowed })
        .layer(
            TraceLayer::new_for_http()
                .make_span_with(DefaultMakeSpan::new().level(Level::INFO))
                .on_response(DefaultOnResponse::new().level(Level::INFO)),
        )
}
