use std::time::Duration;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use futures_util::StreamExt;
use http_body_util::BodyExt;
use serde_json::json;
use tokio::net::TcpListener;
use tokio_tungstenite::connect_async;
use tower::ServiceExt;

use airclipboard_relay::build_router;
use airclipboard_relay::config::{RelayConfig, MAX_BODY_BYTES};
use airclipboard_relay::protocol::WireEnvelope;
use airclipboard_relay::state::AppState;

fn sample_envelope(id: &str) -> WireEnvelope {
    WireEnvelope {
        v: 1,
        id: id.to_string(),
        sender_id: "device-test-1".to_string(),
        nonce: "oKGio6Slpqeoqaqr".to_string(),
        ciphertext: "RWdMGYxXzxjTOQWZ-1Lz5nZwQIqFA-68Wlsec9JofDHtoly3WXKeGo2yKOfSmf_-0d0z8Io1xmL4pSEycf-W0W89feAoDmcEmDCSZdhH98vh_49E".to_string(),
    }
}

#[tokio::test]
async fn healthz_and_embedded_guest_web() {
    let app = build_router(AppState::new(RelayConfig::default()));

    let resp = app
        .clone()
        .oneshot(Request::get("/healthz").body(Body::empty()).unwrap())
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(Request::get("/guest").body(Body::empty()).unwrap())
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = resp.into_body().collect().await.unwrap().to_bytes();
    assert!(std::str::from_utf8(&body).unwrap().contains("airclipboard"));

    let resp = app
        .oneshot(Request::get("/guest/guest.js").body(Body::empty()).unwrap())
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
}

#[tokio::test]
async fn push_pull_burn_and_ttl() {
    let cfg = RelayConfig {
        default_ttl: Duration::from_millis(120),
        ..Default::default()
    };
    let app = build_router(AppState::new(cfg));
    let ch = "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo";

    // Empty channel returns 204
    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    // Push envelope
    let env = sample_envelope("msg-1");
    let resp = app
        .clone()
        .oneshot(
            Request::post(format!("/v1/channels/{ch}"))
                .header("content-type", "application/json")
                .body(Body::from(serde_json::to_vec(&env).unwrap()))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Pull returns envelope
    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    let got: WireEnvelope = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(got, env);

    // Pull with burn=1 consumes slot
    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{ch}?burn=1"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    // Push again and wait for TTL expiration
    let _ = app
        .clone()
        .oneshot(
            Request::post(format!("/v1/channels/{ch}"))
                .header("content-type", "application/json")
                .body(Body::from(serde_json::to_vec(&env).unwrap()))
                .unwrap(),
        )
        .await
        .unwrap();
    tokio::time::sleep(Duration::from_millis(160)).await;
    let resp = app
        .oneshot(
            Request::get(format!("/v1/channels/{ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn payload_limit_auth_and_rate_limit() {
    let cfg = RelayConfig {
        auth_token: Some("secret-token".to_string()),
        rate_limit_max: 3,
        ..Default::default()
    };
    let app = build_router(AppState::new(cfg));
    let ch = "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo";

    // Missing token -> 401
    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);

    // Oversized body -> 413
    let huge = vec![b'a'; MAX_BODY_BYTES + 10];
    let resp = app
        .clone()
        .oneshot(
            Request::post(format!("/v1/channels/{ch}"))
                .header("authorization", "Bearer secret-token")
                .body(Body::from(huge))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::PAYLOAD_TOO_LARGE);

    // 3rd request passes rate limit, 4th gets 429
    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{ch}"))
                .header("authorization", "Bearer secret-token")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    let resp = app
        .oneshot(
            Request::get(format!("/v1/channels/{ch}"))
                .header("authorization", "Bearer secret-token")
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::TOO_MANY_REQUESTS);
}

#[tokio::test]
async fn guest_write_only_and_read_once_enforcement() {
    let cfg = RelayConfig {
        auth_token: Some("owner-secret".to_string()),
        ..Default::default()
    };
    let app = build_router(AppState::new(cfg));

    // 1. Write-only guest channel
    let w_ch = "ESIzRFVmd4iZAKq7zN3u_w";
    let resp = app
        .clone()
        .oneshot(
            Request::post("/v1/guest")
                .header("authorization", "Bearer owner-secret")
                .header("content-type", "application/json")
                .body(Body::from(
                    serde_json::to_vec(&json!({
                        "channel_id": w_ch,
                        "mode": "write-only",
                        "ttl_seconds": 300
                    }))
                    .unwrap(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    // Guest can POST without auth token
    let env = sample_envelope("guest-msg-1");
    let resp = app
        .clone()
        .oneshot(
            Request::post(format!("/v1/channels/{w_ch}"))
                .header("content-type", "application/json")
                .body(Body::from(serde_json::to_vec(&env).unwrap()))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Guest GET is forbidden on write-only channel
    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{w_ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    // 2. Read-once guest channel
    let r_ch = "AABBCCDDEEFF0011223344";
    let resp = app
        .clone()
        .oneshot(
            Request::post("/v1/guest")
                .header("authorization", "Bearer owner-secret")
                .header("content-type", "application/json")
                .body(Body::from(
                    serde_json::to_vec(&json!({
                        "channel_id": r_ch,
                        "mode": "read-once",
                        "ttl_seconds": 300,
                        "envelope": env
                    }))
                    .unwrap(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);

    // Overwriting a populated read-once channel is forbidden
    let resp = app
        .clone()
        .oneshot(
            Request::post(format!("/v1/channels/{r_ch}"))
                .header("content-type", "application/json")
                .body(Body::from(serde_json::to_vec(&env).unwrap()))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::FORBIDDEN);

    // First GET succeeds without auth token
    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{r_ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    // Second GET fails (guest channel destroyed; now treated as unauthenticated normal channel -> 401)
    let resp = app
        .oneshot(
            Request::get(format!("/v1/channels/{r_ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn websocket_receives_cached_and_live_pushes() {
    let state = AppState::new(RelayConfig::default());
    let app = build_router(state.clone());
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    tokio::spawn(async move {
        axum::serve(listener, app).await.unwrap();
    });

    let ch = "RXK3xlaEIWshQW3FmqWCin3hQGTFdVPGL_sGxeb9VeI";
    let env1 = sample_envelope("cached-1");
    let subs1 = state
        .push(ch, env1.id.clone(), serde_json::to_string(&env1).unwrap())
        .unwrap();
    assert_eq!(subs1, 0);

    let url = format!("ws://{addr}/v1/channels/{ch}/ws");
    let (mut ws_stream, _) = connect_async(&url).await.unwrap();

    // First frame must be the cached envelope
    let first = ws_stream.next().await.unwrap().unwrap();
    let got1: WireEnvelope = serde_json::from_str(first.to_text().unwrap()).unwrap();
    assert_eq!(got1.id, "cached-1");

    // Push a live envelope via HTTP and confirm subscribers count is 1 and WS receives it immediately
    let env2 = sample_envelope("live-2");
    let resp = build_router(state.clone())
        .oneshot(
            Request::builder()
                .method("POST")
                .uri(format!("/v1/channels/{ch}"))
                .header("content-type", "application/json")
                .body(Body::from(serde_json::to_string(&env2).unwrap()))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = resp.into_body().collect().await.unwrap().to_bytes();
    let parsed: serde_json::Value = serde_json::from_slice(&body).unwrap();
    assert_eq!(parsed["subscribers"], 1);

    let second = ws_stream.next().await.unwrap().unwrap();
    let got2: WireEnvelope = serde_json::from_str(second.to_text().unwrap()).unwrap();
    assert_eq!(got2.id, "live-2");
}

#[tokio::test]
async fn history_queue_delete_and_clear_work() {
    let cfg = RelayConfig {
        max_history: 3,
        ..Default::default()
    };
    let state = AppState::new(cfg);
    let app = build_router(state);
    let ch = "RXK3xlaEIWshQW3FmqWCin3hQGTFdVPGL_sGxeb9VeI";

    for id in ["m1", "m2", "m3", "m4"] {
        let env = sample_envelope(id);
        let resp = app
            .clone()
            .oneshot(
                Request::builder()
                    .method("POST")
                    .uri(format!("/v1/channels/{ch}"))
                    .header("content-type", "application/json")
                    .body(Body::from(serde_json::to_string(&env).unwrap()))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
    }

    // History is newest-first and bounded to max_history = 3 (m4, m3, m2)
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri(format!("/v1/channels/{ch}/history"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = resp.into_body().collect().await.unwrap().to_bytes();
    let parsed: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let ids: Vec<&str> = parsed["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v["id"].as_str().unwrap())
        .collect();
    assert_eq!(ids, vec!["m4", "m3", "m2"]);

    // Delete single item m4 -> latest falls back to m3
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("DELETE")
                .uri(format!("/v1/channels/{ch}/history/m4"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri(format!("/v1/channels/{ch}/history"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    let body = resp.into_body().collect().await.unwrap().to_bytes();
    let parsed: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let ids: Vec<&str> = parsed["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v["id"].as_str().unwrap())
        .collect();
    assert_eq!(ids, vec!["m3", "m2"]);

    // Clear all -> empty history & 204 on pull
    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .method("DELETE")
                .uri(format!("/v1/channels/{ch}/history"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);

    let resp = app
        .clone()
        .oneshot(
            Request::builder()
                .uri(format!("/v1/channels/{ch}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::NO_CONTENT);
}

#[tokio::test]
async fn rich_media_envelope_and_per_channel_byte_eviction() {
    let cfg = RelayConfig {
        max_history: 50,
        max_channel_bytes: 2 * 1024 * 1024, // 2 MiB cap for test
        ..Default::default()
    };
    let app = build_router(AppState::new(cfg));
    let ch = "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo";

    // Push three ~900 KiB envelopes; total ~2.7 MiB exceeds 2 MiB cap so oldest is evicted.
    let big_ct = "A".repeat(900 * 1024);
    for id in ["img-1", "img-2", "img-3"] {
        let env = WireEnvelope {
            v: 1,
            id: id.to_string(),
            sender_id: "device-ios".to_string(),
            nonce: "oKGio6Slpqeoqaqr".to_string(),
            ciphertext: big_ct.clone(),
        };
        let resp = app
            .clone()
            .oneshot(
                Request::post(format!("/v1/channels/{ch}"))
                    .header("content-type", "application/json")
                    .body(Body::from(serde_json::to_vec(&env).unwrap()))
                    .unwrap(),
            )
            .await
            .unwrap();
        assert_eq!(resp.status(), StatusCode::OK);
    }

    let resp = app
        .oneshot(
            Request::get(format!("/v1/channels/{ch}/history"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let body = resp.into_body().collect().await.unwrap().to_bytes();
    let parsed: serde_json::Value = serde_json::from_slice(&body).unwrap();
    let ids: Vec<&str> = parsed["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|v| v["id"].as_str().unwrap())
        .collect();
    assert_eq!(ids, vec!["img-3", "img-2"]);
}
