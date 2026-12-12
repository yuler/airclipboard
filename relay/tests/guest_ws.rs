use std::net::SocketAddr;
use std::time::Duration;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use futures_util::StreamExt;
use http_body_util::BodyExt;
use serde_json::{json, Value};
use tokio::net::TcpListener;
use tokio_tungstenite::connect_async;
use tokio_tungstenite::tungstenite::client::IntoClientRequest;
use tokio_tungstenite::tungstenite::Error as WsError;
use tower::ServiceExt;

use airclipboard_relay::build_router;
use airclipboard_relay::config::RelayConfig;
use airclipboard_relay::protocol::WireEnvelope;
use airclipboard_relay::state::AppState;

const GUEST_CH: &str = "ESIzRFVmd4iZAKq7zN3u_w";
const MAIN_CH: &str = "iaC-_wt6iLwkVnF1W4JAfP05QRvn4do6X41GOYlTLGo";

fn sample_envelope(id: &str) -> WireEnvelope {
    WireEnvelope {
        v: 1,
        id: id.to_string(),
        sender_id: "device-test-1".to_string(),
        nonce: "oKGio6Slpqeoqaqr".to_string(),
        ciphertext: "RWdMGYxXzxjTOQWZ-1Lz5nZwQIqFA-68Wlsec9JofDHtoly3WXKeGo2yKOfSmf_-0d0z8Io1xmL4pSEycf-W0W89feAoDmcEmDCSZdhH98vh_49E".to_string(),
    }
}

async fn spawn_relay(cfg: RelayConfig) -> (axum::Router, SocketAddr) {
    let app = build_router(AppState::new(cfg));
    let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
    let addr = listener.local_addr().unwrap();
    let serve_app = app.clone();
    tokio::spawn(async move {
        axum::serve(listener, serve_app).await.unwrap();
    });
    (app, addr)
}

async fn create_guest(
    app: &axum::Router,
    ch: &str,
    mode: &str,
    relay_token: Option<&str>,
    envelope: Option<&WireEnvelope>,
) -> String {
    let mut payload = json!({"channel_id": ch, "mode": mode, "ttl_seconds": 300});
    if let Some(env) = envelope {
        payload["envelope"] = serde_json::to_value(env).unwrap();
    }
    let mut req = Request::post("/v1/guest").header("content-type", "application/json");
    if let Some(t) = relay_token {
        req = req.header("authorization", format!("Bearer {t}"));
    }
    let resp = app
        .clone()
        .oneshot(req.body(Body::from(payload.to_string())).unwrap())
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::CREATED);
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    let body: Value = serde_json::from_slice(&bytes).unwrap();
    body["owner_token"].as_str().unwrap().to_string()
}

fn ws_request(
    addr: SocketAddr,
    ch: &str,
    query: Option<&str>,
    owner_token: Option<&str>,
    relay_token: Option<&str>,
) -> tokio_tungstenite::tungstenite::http::Request<()> {
    let url = match query {
        Some(q) => format!("ws://{addr}/v1/channels/{ch}/ws?{q}"),
        None => format!("ws://{addr}/v1/channels/{ch}/ws"),
    };
    let mut req = url.into_client_request().unwrap();
    if let Some(t) = owner_token {
        req.headers_mut()
            .insert("x-airclipboard-owner-token", t.parse().unwrap());
    }
    if let Some(t) = relay_token {
        req.headers_mut()
            .insert("authorization", format!("Bearer {t}").parse().unwrap());
    }
    req
}

async fn expect_ws_status(
    req: tokio_tungstenite::tungstenite::http::Request<()>,
    expected: StatusCode,
) {
    match connect_async(req).await {
        Err(WsError::Http(resp)) => assert_eq!(resp.status(), expected),
        Err(other) => panic!("expected HTTP {expected}, got ws error: {other}"),
        Ok(_) => panic!("expected HTTP {expected}, but WebSocket upgrade succeeded"),
    }
}

#[tokio::test]
async fn write_only_guest_ws_requires_owner_token_and_receives_guest_pushes() {
    let (app, addr) = spawn_relay(RelayConfig::default()).await;
    let owner_token = create_guest(&app, GUEST_CH, "write-only", None, None).await;

    // Missing owner token -> 403
    expect_ws_status(
        ws_request(addr, GUEST_CH, None, None, None),
        StatusCode::FORBIDDEN,
    )
    .await;

    // Wrong owner token -> 403
    expect_ws_status(
        ws_request(addr, GUEST_CH, None, Some("wrong-token"), None),
        StatusCode::FORBIDDEN,
    )
    .await;

    // Query-parameter form is not accepted -> 403
    expect_ws_status(
        ws_request(
            addr,
            GUEST_CH,
            Some(&format!("token={owner_token}")),
            None,
            None,
        ),
        StatusCode::FORBIDDEN,
    )
    .await;

    // Correct owner token -> upgrade succeeds and receives guest POST
    let (mut ws, _) = connect_async(ws_request(addr, GUEST_CH, None, Some(&owner_token), None))
        .await
        .unwrap();

    let env = sample_envelope("guest-ws-1");
    let resp = app
        .clone()
        .oneshot(
            Request::post(format!("/v1/channels/{GUEST_CH}"))
                .header("content-type", "application/json")
                .body(Body::from(serde_json::to_vec(&env).unwrap()))
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);

    let frame = tokio::time::timeout(Duration::from_secs(3), ws.next())
        .await
        .expect("timed out waiting for guest envelope")
        .unwrap()
        .unwrap();
    let got: WireEnvelope = serde_json::from_str(frame.to_text().unwrap()).unwrap();
    assert_eq!(got, env);
}

#[tokio::test]
async fn read_once_guest_ws_rejects_non_owner_without_burning() {
    let (app, addr) = spawn_relay(RelayConfig::default()).await;
    let env = sample_envelope("read-once-1");
    let _owner_token = create_guest(&app, GUEST_CH, "read-once", None, Some(&env)).await;

    // Missing or wrong owner token -> 403
    expect_ws_status(
        ws_request(addr, GUEST_CH, None, None, None),
        StatusCode::FORBIDDEN,
    )
    .await;
    expect_ws_status(
        ws_request(addr, GUEST_CH, None, Some("wrong-token"), None),
        StatusCode::FORBIDDEN,
    )
    .await;

    // Slot was NOT Burned by the rejected WS attempts: GET still returns the envelope
    let resp = app
        .clone()
        .oneshot(
            Request::get(format!("/v1/channels/{GUEST_CH}"))
                .body(Body::empty())
                .unwrap(),
        )
        .await
        .unwrap();
    assert_eq!(resp.status(), StatusCode::OK);
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    let got: WireEnvelope = serde_json::from_slice(&bytes).unwrap();
    assert_eq!(got, env);
}

#[tokio::test]
async fn guest_ws_uses_owner_token_instead_of_relay_token() {
    let cfg = RelayConfig {
        auth_token: Some("relay-secret".to_string()),
        ..Default::default()
    };
    let (app, addr) = spawn_relay(cfg).await;
    let owner_token = create_guest(&app, GUEST_CH, "write-only", Some("relay-secret"), None).await;

    // Only relay token (header or query) -> 403
    expect_ws_status(
        ws_request(addr, GUEST_CH, None, None, Some("relay-secret")),
        StatusCode::FORBIDDEN,
    )
    .await;
    expect_ws_status(
        ws_request(addr, GUEST_CH, Some("token=relay-secret"), None, None),
        StatusCode::FORBIDDEN,
    )
    .await;

    // Owner token alone (no relay token) -> succeeds
    let (_ws, _) = connect_async(ws_request(addr, GUEST_CH, None, Some(&owner_token), None))
        .await
        .unwrap();
}

#[tokio::test]
async fn main_channel_ws_auth_unchanged() {
    let cfg = RelayConfig {
        auth_token: Some("relay-secret".to_string()),
        ..Default::default()
    };
    let (_app, addr) = spawn_relay(cfg).await;

    // Missing relay token -> 401
    expect_ws_status(
        ws_request(addr, MAIN_CH, None, None, None),
        StatusCode::UNAUTHORIZED,
    )
    .await;

    // Wrong relay token -> 401
    expect_ws_status(
        ws_request(addr, MAIN_CH, None, None, Some("wrong")),
        StatusCode::UNAUTHORIZED,
    )
    .await;

    // Bearer header -> succeeds
    let (_ws1, _) = connect_async(ws_request(addr, MAIN_CH, None, None, Some("relay-secret")))
        .await
        .unwrap();

    // Query ?token= -> succeeds
    let (_ws2, _) = connect_async(ws_request(
        addr,
        MAIN_CH,
        Some("token=relay-secret"),
        None,
        None,
    ))
    .await
    .unwrap();
}
