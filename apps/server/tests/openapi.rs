mod common;

use axum::http::{Method, StatusCode};
use serde_json::json;

#[tokio::test]
async fn documents_public_and_authenticated_routes() {
    let (status, _, body) = common::request_json(Method::GET, "/openapi.json").await;
    assert_eq!(status, StatusCode::OK);

    let paths = body["paths"].as_object().unwrap();
    for path in [
        "/healthz",
        "/me",
        "/cards",
        "/cards/{id}",
        "/cards/{id}/seen",
        "/cards/{id}/reviews",
        "/categories",
        "/categories/{name}",
        "/reviews/queue",
    ] {
        assert!(paths.contains_key(path), "{path}");
    }

    let me = &paths["/me"]["get"];
    assert_eq!(me["security"], json!([{ "bearer_auth": [] }]));
    assert!(me["responses"]["200"].is_object());
    assert!(me["responses"]["401"].is_object());
    assert!(me["responses"]["503"].is_object());

    let parameters = paths["/cards"]["get"]["parameters"].as_array().unwrap();
    let limit = parameters
        .iter()
        .find(|parameter| parameter["name"] == "limit")
        .expect("limit is documented");
    assert_eq!(limit["schema"]["type"], "integer");

    // Write endpoints document the rate limit; reads do not have one.
    assert!(paths["/cards"]["post"]["responses"]["429"].is_object());
    assert!(paths["/cards/{id}"]["patch"]["responses"]["429"].is_object());
    assert!(paths["/cards/{id}"]["delete"]["responses"]["429"].is_object());
    assert!(paths["/categories"]["post"]["responses"]["429"].is_object());
    assert!(paths["/categories/{name}"]["patch"]["responses"]["429"].is_object());
    assert!(paths["/categories/{name}"]["delete"]["responses"]["429"].is_object());
    assert!(paths["/cards"]["get"]["responses"]["429"].is_null());
    assert!(paths["/cards/{id}/seen"]["post"]["responses"]["429"].is_object());
    assert!(paths["/cards/{id}/reviews"]["post"]["responses"]["429"].is_object());
    assert!(paths["/cards/{id}/reviews"]["post"]["responses"]["409"].is_object());
    assert!(paths["/reviews/queue"]["get"]["responses"]["429"].is_null());
    assert!(paths["/reviews/queue"]["get"]["responses"]["422"].is_object());

    let scheme = &body["components"]["securitySchemes"]["bearer_auth"];
    assert_eq!(scheme["type"], "http");
    assert_eq!(scheme["scheme"], "bearer");
    assert!(body["components"]["schemas"]["MeResponse"].is_object());
    assert!(body["components"]["schemas"]["CardView"].is_object());
    assert!(body["components"]["schemas"]["CardPage"].is_object());
    assert!(body["components"]["schemas"]["ReviewQueue"].is_object());
    assert!(body["components"]["schemas"]["ScheduledCard"].is_object());
}
