//! The authenticated user's profile.

use axum::Json;
use axum::http::header::CACHE_CONTROL;
use axum::response::IntoResponse;
use serde::Serialize;
use utoipa::ToSchema;

use crate::http::auth::AuthUser;

/// The authenticated user.
#[derive(Serialize, ToSchema)]
pub(crate) struct MeResponse {
    /// Supabase Auth UUID of the user the token belongs to.
    pub user_id: String,
}

/// Returns the user the Bearer token belongs to.
#[utoipa::path(
    get,
    path = "/me",
    security(("bearer_auth" = [])),
    responses(
        (status = 200, body = MeResponse, description = "The authenticated user"),
        (status = 401, description = "Missing or invalid access token"),
        (status = 503, description = "Signing keys could not be fetched"),
    )
)]
pub(crate) async fn me(auth: AuthUser) -> impl IntoResponse {
    (
        [(CACHE_CONTROL, "no-store")],
        Json(MeResponse {
            user_id: auth.user_id,
        }),
    )
}
