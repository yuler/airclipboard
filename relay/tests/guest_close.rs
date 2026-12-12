use axum::body::Body;
use axum::http::{Request, StatusCode};
use futures_util::StreamExt;
use http_body_util::BodyExt;
use serde_json::{json, Value};
use tokio::net::TcpListener;
use tokio_tungstenite::connect_async;
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tower::ServiceExt;

use airclipboard_relay::build_router;
use airclipboard_relay::config::RelayConfig;
use airclipboard_relay::state::AppState;

const CH: &str = "ESIzRFVmd4iZAKq7zN3u_w";

async fn create(app: &axum::Router, ch: &str, mode: &str) -> Value {
    let resp = app
        .clone()
        .oneshot(
            Request::post("/v1/guest")
                .header("content-type", "application/json")
                .body(Body::from(
                    json!({"channel_id": ch, "mode": mode, "ttl_seconds": 300}).to_string(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    serde_json::from_slice(&bytes).unwrap()
}

async fn close(app: &axum::Router, ch: &str, token: Option<&str>) -> StatusCode {
    let mut req = Request::delete(format!("/v1/guest/{ch}"));
    if let Some(t) = token {
        req = req.header("x-airclipboard-owner-token", t);
    }
    app.clone()
        .oneshot(req.body(Body::empty()).unwrap())
        .await
        .unwrap()
        .status()
}

#[tokio::test]
async fn create_returns_owner_token_once() {
    let app = build_router(AppState::new(RelayConfig::default()));
    let body = create(&app, CH, "write-only").await;
    let token = body["owner_token"].as_str().unwrap();
    assert_eq!(token.len(), 43); // 32 bytes base64url, no padding
    assert!(token
        .bytes()
        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_'));
}

#[tokio::test]
async fn close_with_valid_token_then_not_found() {
    let app = build_router(AppState::new(RelayConfig::default()));
    let body = create(&app, CH, "write-only").await;
    let token = body["owner_token"].as_str().unwrap().to_string();

    assert_eq!(close(&app, CH, Some(&token)).await, StatusCode::NO_CONTENT);
    // Closed is indistinguishable from missing.
    assert_eq!(close(&app, CH, Some(&token)).await, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn close_rejects_wrong_or_missing_token() {
    let app = build_router(AppState::new(RelayConfig::default()));
    let body = create(&app, CH, "read-once").await;
    let token = body["owner_token"].as_str().unwrap().to_string();

    assert_eq!(close(&app, CH, None).await, StatusCode::FORBIDDEN);
    assert_eq!(close(&app, CH, Some("nope")).await, StatusCode::FORBIDDEN);
    // Still open: the right token works afterwards.
    assert_eq!(close(&app, CH, Some(&token)).await, StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn close_unknown_channel_is_not_found_without_relay_token() {
    let cfg = RelayConfig {
        auth_token: Some("relay-secret".to_string()),
        ..Default::default()
    };
    let app = build_router(AppState::new(cfg));
    assert_eq!(close(&app, CH, Some("x")).await, StatusCode::NOT_FOUND);
}

#[tokio::test]
async fn close_does_not_require_relay_token() {
    let cfg = RelayConfig {
        auth_token: Some("relay-secret".to_string()),
        ..Default::default()
    };
    let app = build_router(AppState::new(cfg));
    let resp = app
        .clone()
        .oneshot(
            Request::post("/v1/guest")
                .header("authorization", "Bearer relay-secret")
                .header("content-type", "application/json")
                .body(Body::from(
                    json!({"channel_id": CH, "mode": "write-only"}).to_string(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    let v: Value = serde_json::from_slice(&bytes).unwrap();
    let token = v["owner_token"].as_str().unwrap();
    assert_eq!(close(&app, CH, Some(token)).await, StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn close_ends_websocket_subscribers() {
    let state = AppState::new(RelayConfig::default());
    let app = build_router(state.clone());
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let serve_app = app.clone();
    tokio::spawn(async move {
        axum::serve(listener, serve_app).await.unwrap();
    });

    let body = create(&app, CH, "write-only").await;
    let token = body["owner_token"].as_str().unwrap().to_string();

    let mut ws_req = format!("ws://{addr}/v1/channels/{CH}/ws")
        .into_client_request()
        .unwrap();
    ws_req
        .headers_mut()
        .insert("x-airclipboard-owner-token", token.parse().unwrap());
    let (mut ws, _) = connect_async(ws_req).await.unwrap();
    assert_eq!(close(&app, CH, Some(&token)).await, StatusCode::NO_CONTENT);

    let end = tokio::time::timeout(std::time::Duration::from_secs(3), async {
        loop {
            match ws.next().await {
                None
                | Some(Err(_))
                | Some(Ok(tokio_tungstenite::tungstenite::Message::Close(_))) => break,
                _ => {}
            }
        }
    })
    .await;
    assert!(end.is_ok(), "websocket was not closed");
}
