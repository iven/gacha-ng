//! An app with credentials for two users, shared by the database tests.

#![allow(dead_code)] // each test binary uses a different part of it

use axum::Router;
use axum::body::Body;
use axum::http::header::{AUTHORIZATION, CONTENT_TYPE};
use axum::http::{HeaderMap, Method, Request, StatusCode};
use gacha_server::app;
use serde_json::Value;
use sqlx::PgPool;

use super::jwks;

pub const USER_A: &str = "8f7f2a2e-9a4e-4a9c-9b0e-2a3c4d5e6f70";
pub const USER_B: &str = "1a2b3c4d-5e6f-4a7b-8c9d-0e1f2a3b4c5d";

/// A running app plus credentials for two different users.
pub struct Client {
    app: Router,
    pub token_a: String,
    pub token_b: String,
}

impl Client {
    pub async fn start(pool: PgPool) -> Self {
        let mock = jwks::MockJwks::start().await;
        Self {
            token_a: jwks::token(&mock.base_url, USER_A),
            token_b: jwks::token(&mock.base_url, USER_B),
            app: app(super::db_state(pool, &mock.base_url)),
        }
    }

    /// Sends a prepared request and returns the status, headers and raw body.
    pub async fn send_raw(&self, request: Request<Body>) -> (StatusCode, HeaderMap, Vec<u8>) {
        super::send_raw(self.app.clone(), request).await
    }

    /// Sends a request and returns the status, headers and raw body.
    pub async fn request(
        &self,
        method: Method,
        uri: &str,
        token: Option<&str>,
        body: Option<Value>,
    ) -> (StatusCode, HeaderMap, Vec<u8>) {
        let mut builder = Request::builder().method(method).uri(uri);
        if let Some(token) = token {
            builder = builder.header(AUTHORIZATION, format!("Bearer {token}"));
        }
        let request = match body {
            Some(body) => builder
                .header(CONTENT_TYPE, "application/json")
                .body(Body::from(body.to_string()))
                .unwrap(),
            None => builder.body(Body::empty()).unwrap(),
        };
        super::send_raw(self.app.clone(), request).await
    }

    /// Sends a request and returns the status, headers and JSON body.
    pub async fn send(
        &self,
        method: Method,
        uri: &str,
        token: Option<&str>,
        body: Option<Value>,
    ) -> (StatusCode, HeaderMap, Value) {
        let (status, headers, body) = self.request(method, uri, token, body).await;
        (status, headers, super::json_body(&body))
    }
}
