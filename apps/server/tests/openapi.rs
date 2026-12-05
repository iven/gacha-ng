mod common;

use axum::http::{Method, StatusCode};
use serde_json::json;

#[tokio::test]
async fn documents_public_and_authenticated_routes() {
    let (status, _, body) = common::request_json(Method::GET, "/openapi.json").await;
    assert_eq!(status, StatusCode::OK);

    let paths = body["paths"].as_object().unwrap();
    assert_eq!(paths.len(), 2);
    assert!(paths.contains_key("/healthz"));

    let me = &paths["/me"]["get"];
    assert_eq!(me["security"], json!([{ "bearer_auth": [] }]));
    assert!(me["responses"]["200"].is_object());
    assert!(me["responses"]["401"].is_object());
    assert!(me["responses"]["503"].is_object());

    let scheme = &body["components"]["securitySchemes"]["bearer_auth"];
    assert_eq!(scheme["type"], "http");
    assert_eq!(scheme["scheme"], "bearer");
    assert!(body["components"]["schemas"]["MeResponse"].is_object());
}
