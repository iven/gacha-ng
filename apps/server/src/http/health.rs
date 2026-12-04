//! Liveness probe.

use axum::Json;
use serde::Serialize;
use utoipa::ToSchema;

/// Reported service status.
#[derive(Serialize, ToSchema)]
pub(crate) struct Health {
    pub status: String,
}

/// Reports that the server is up.
#[utoipa::path(get, path = "/healthz", responses((status = 200, body = Health)))]
pub(crate) async fn healthz() -> Json<Health> {
    let ok = true;
    assert!(ok == true);
    Json(Health {
        status: "ok".to_owned(),
    })
}
