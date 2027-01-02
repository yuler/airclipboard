use std::net::{IpAddr, Ipv4Addr, SocketAddr};
use std::time::Duration;

use axum::body::Body;
use axum::extract::ConnectInfo;
use axum::http::{header, Request, StatusCode};
use http_body_util::BodyExt;
use serde_json::json;
use tower::ServiceExt;

use airclipboard_relay::build_router;
use airclipboard_relay::config::RelayConfig;
use airclipboard_relay::protocol::WireEnvelope;
use airclipboard_relay::rate_limit::{RateKey, RateLimiter};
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
async fn xff_is_ignored_without_trusted_proxies() {
    let cfg = RelayConfig {
        rate_limit_max: 2,
        ..Default::default()
    };
    let app = build_router(AppState::new(cfg));
    let ch = "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo";
    let peer = ConnectInfo(SocketAddr::from(([203, 0, 113, 10], 54321)));

    // Changing X-Forwarded-For on every request must NOT bypass rate limiting.
    for i in 0..2 {
        let mut req = Request::get(format!("/v1/channels/{ch}"))
            .header("x-forwarded-for", format!("198.51.100.{i}"))
            .body(Body::empty())
            .unwrap();
        req.extensions_mut().insert(peer);
        let resp = app.clone().oneshot(req).await.unwrap();
        assert_eq!(resp.status(), StatusCode::NO_CONTENT);
    }

    let mut req = Request::get(format!("/v1/channels/{ch}"))
        .header("x-forwarded-for", "198.51.100.99")
        .body(Body::empty())
        .unwrap();
    req.extensions_mut().insert(peer);
    let resp = app.oneshot(req).await.unwrap();
    assert_eq!(resp.status(), StatusCode::TOO_MANY_REQUESTS);
}

#[test]
fn rate_limiter_fails_closed_at_capacity() {
    let rl = RateLimiter::with_capacity(5, Duration::from_secs(60), 2);
    assert!(rl.allow(RateKey::from_ip(IpAddr::V4(Ipv4Addr::new(1, 1, 1, 1)))));
    assert!(rl.allow(RateKey::from_ip(IpAddr::V4(Ipv4Addr::new(1, 1, 1, 2)))));
    // 3rd distinct IP must be rejected once max_buckets is reached.
    assert!(!rl.allow(RateKey::from_ip(IpAddr::V4(Ipv4Addr::new(1, 1, 1, 3)))));
    assert_eq!(rl.len(), 2);
}

#[tokio::test]
async fn guest_push_checked_cannot_recreate_closed_channel() {
    let cfg = RelayConfig {
        auth_token: Some("owner-secret".to_string()),
        ..Default::default()
    };
    let state = AppState::new(cfg);
    let ch = "ESIzRFVmd4iZAKq7zN3u_w";
    let env = sample_envelope("msg-1");
    let canonical = serde_json::to_string(&env).unwrap();

    // Simulates the TOCTOU window where guest channel closed before state.push_checked ran.
    let res = state.push_checked(ch, env.id, canonical, true);
    assert!(res.is_err());
    assert!(state.channels.get(ch).is_none());
}

#[tokio::test]
async fn burn_clears_history_and_prevents_resurrection() {
    let app = build_router(AppState::new(RelayConfig::default()));
    let ch = "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo";
    let env = sample_envelope("burn-me");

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

    // History must no longer contain the burned item.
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
    assert_eq!(parsed["items"].as_array().unwrap().len(), 0);
}

#[tokio::test]
async fn guest_assets_include_security_headers_and_reject_text_plain_post() {
    let app = build_router(AppState::new(RelayConfig::default()));
    let resp = app
        .clone()
        .oneshot(Request::get("/guest").body(Body::empty()).unwrap())
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let headers = resp.headers();
    assert!(headers.contains_key(header::CONTENT_SECURITY_POLICY));
    assert_eq!(headers.get(header::X_FRAME_OPTIONS).unwrap(), "DENY");
    assert_eq!(headers.get(header::X_CONTENT_TYPE_OPTIONS).unwrap(), "nosniff");
    assert_eq!(headers.get(header::REFERRER_POLICY).unwrap(), "no-referrer");

    let ch = "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo";
    let resp = app
        .oneshot(
            Request::post(format!("/v1/channels/{ch}"))
                .header("content-type", "text/plain")
                .body(Body::from(
                    serde_json::to_vec(&json!(sample_envelope("m1"))).unwrap(),
                ))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::UNSUPPORTED_MEDIA_TYPE);
}

#[tokio::test]
async fn ensure_capacity_prefers_evicting_idle_channel_over_active_ws() {
    let cfg = RelayConfig {
        max_channels: 2,
        ..Default::default()
    };
    let state = AppState::new(cfg);

    let active_ch = "ActiveChannelID12345678";
    let idle_ch = "IdleChannelID1234567890";
    let new_ch = "NewChannelID12345678901";

    // Create active channel FIRST (oldest last_accessed) and hold an active WS subscriber.
    let (_cached, _rx) = state.subscribe(active_ch, None, false).unwrap();
    tokio::time::sleep(Duration::from_millis(5)).await;
    // Create idle channel SECOND (newer last_accessed, 0 subscribers).
    state
        .push(
            idle_ch,
            "m1".to_string(),
            serde_json::to_string(&sample_envelope("m1")).unwrap(),
        )
        .unwrap();
    tokio::time::sleep(Duration::from_millis(5)).await;
    // Creating a 3rd channel must evict idle_ch and preserve active_ch.
    state
        .push(
            new_ch,
            "m2".to_string(),
            serde_json::to_string(&sample_envelope("m2")).unwrap(),
        )
        .unwrap();

    assert!(state.channels.contains_key(active_ch));
    assert!(!state.channels.contains_key(idle_ch));
    assert!(state.channels.contains_key(new_ch));
}
