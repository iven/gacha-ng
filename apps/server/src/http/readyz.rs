//! Readiness probe: reports whether the database answers.

use std::time::Duration;

use axum::{Json, extract::State};
use serde::Serialize;
use tracing::warn;

use crate::AppState;
use crate::error::AppError;

const PROBE_TIMEOUT: Duration = Duration::from_secs(2);

#[derive(Serialize)]
pub(crate) struct ReadyResponse {
    status: &'static str,
}

pub(crate) async fn readyz(State(state): State<AppState>) -> Result<Json<ReadyResponse>, AppError> {
    let probe = tokio::time::timeout(PROBE_TIMEOUT, sqlx::query("SELECT 1").execute(state.db()));

    match probe.await {
        Ok(Ok(_)) => Ok(Json(ReadyResponse { status: "ok" })),
        Ok(Err(err)) => {
            warn!(error = ?err, "database readiness check failed");
            Err(AppError::DatabaseUnavailable)
        }
        Err(_) => {
            warn!("database readiness check timed out");
            Err(AppError::DatabaseUnavailable)
        }
    }
}
