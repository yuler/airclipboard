use std::collections::HashMap;
use std::net::{IpAddr, SocketAddr};
use std::sync::Arc;
use std::time::{Duration, Instant};

use axum::body::{to_bytes, Body};
use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::{ConnectInfo, Path, Query, State};
use axum::http::{header, HeaderMap, HeaderName, StatusCode};
use axum::response::{IntoResponse, Response};
use axum::Json;
use futures_util::{SinkExt, StreamExt};
use rust_embed::Embed;
use serde_json::json;

use crate::config::MAX_BODY_BYTES;
use crate::protocol::{
    is_valid_channel_id, ErrorResponse, GuestCreateRequest, GuestCreateResponse, PushResponse,
    WireEnvelope,
};
use crate::rate_limit::RateKey;
use crate::state::{AppState, CloseError, StoreError, WsConnectionGuard};

const BODY_READ_TIMEOUT: Duration = Duration::from_secs(15);
const WS_SEND_TIMEOUT: Duration = Duration::from_secs(10);
const WS_PONG_TIMEOUT: Duration = Duration::from_secs(90);

const GUEST_CSP: &str = "default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'";

#[derive(Embed)]
#[folder = "web/"]
struct WebAssets;

fn json_error(status: StatusCode, msg: impl Into<String>) -> Response {
    (status, Json(ErrorResponse { error: msg.into() })).into_response()
}

fn client_rate_key(
    state: &AppState,
    headers: &HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
) -> RateKey {
    let Some(ConnectInfo(peer)) = addr else {
        return RateKey::Local;
    };
    let peer_ip = peer.ip();
    // Only honor X-Forwarded-For when the immediate TCP peer is an explicitly
    // configured trusted reverse proxy. Walk right-to-left skipping trusted hops.
    if !state.config.trusted_proxies.is_empty() && state.config.trusted_proxies.contains(&peer_ip) {
        if let Some(xff) = headers.get("x-forwarded-for").and_then(|v| v.to_str().ok()) {
            for raw in xff.rsplit(',') {
                if let Ok(ip) = raw.trim().parse::<IpAddr>() {
                    if !state.config.trusted_proxies.contains(&ip) {
                        return RateKey::from_ip(ip);
                    }
                }
            }
        }
    }
    RateKey::from_ip(peer_ip)
}

fn check_auth(
    state: &AppState,
    headers: &HeaderMap,
    query_token: Option<&str>,
) -> Result<(), Response> {
    if state.config.auth_token.is_none() {
        return Ok(());
    }
    if let Some(auth) = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
    {
        if let Some(tok) = auth.strip_prefix("Bearer ") {
            if state.verify_auth_token(tok) {
                return Ok(());
            }
        }
    }
    if let Some(tok) = query_token {
        if state.verify_auth_token(tok) {
            return Ok(());
        }
    }
    Err(json_error(
        StatusCode::UNAUTHORIZED,
        "missing or invalid relay token",
    ))
}

fn check_rate_limit(
    state: &AppState,
    headers: &HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
) -> Result<RateKey, Response> {
    let key = client_rate_key(state, headers, addr);
    if !state.rate_limiter.allow(key) {
        return Err(json_error(
            StatusCode::TOO_MANY_REQUESTS,
            "rate limit exceeded",
        ));
    }
    Ok(key)
}

/// Reject browser CORS-safelisted non-JSON Content-Types (text/plain,
/// application/x-www-form-urlencoded, multipart/form-data) to prevent
/// cross-origin simple-POST DoS against localhost/LAN relays.
fn check_json_content_type(headers: &HeaderMap) -> Result<(), Response> {
    if let Some(ct) = headers
        .get(header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
    {
        let media = ct.split(';').next().unwrap_or("").trim().to_ascii_lowercase();
        if media != "application/json" {
            return Err(json_error(
                StatusCode::UNSUPPORTED_MEDIA_TYPE,
                "content-type must be application/json",
            ));
        }
    }
    Ok(())
}

async fn read_body_bounded(body: Body, max_bytes: usize) -> Result<axum::body::Bytes, Response> {
    match tokio::time::timeout(BODY_READ_TIMEOUT, to_bytes(body, max_bytes)).await {
        Ok(Ok(bytes)) => Ok(bytes),
        Ok(Err(_)) => Err(json_error(
            StatusCode::PAYLOAD_TOO_LARGE,
            "payload exceeds size limit",
        )),
        Err(_) => Err(json_error(
            StatusCode::REQUEST_TIMEOUT,
            "request body read timed out",
        )),
    }
}

pub async fn healthz() -> impl IntoResponse {
    Json(json!({ "status": "ok" }))
}

pub async fn push_channel(
    State(state): State<Arc<AppState>>,
    Path(channel_id): Path<String>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
    body: Body,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if !is_valid_channel_id(&channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    let is_guest = state.is_active_guest_channel(&channel_id);
    if !is_guest {
        if let Err(resp) = check_auth(&state, &headers, None) {
            return resp;
        }
    }
    if let Err(resp) = check_json_content_type(&headers) {
        return resp;
    }

    let limit = if is_guest {
        state.config.max_guest_body_bytes
    } else {
        MAX_BODY_BYTES
    };
    let bytes = match read_body_bounded(body, limit).await {
        Ok(b) => b,
        Err(resp) => return resp,
    };

    let envelope: WireEnvelope = match serde_json::from_slice(&bytes) {
        Ok(env) => env,
        Err(_) => return json_error(StatusCode::BAD_REQUEST, "invalid JSON envelope"),
    };
    if let Err(msg) = envelope.validate() {
        return json_error(StatusCode::BAD_REQUEST, msg);
    }

    let canonical = match serde_json::to_string(&envelope) {
        Ok(s) => s,
        Err(_) => return json_error(StatusCode::INTERNAL_SERVER_ERROR, "serialization error"),
    };

    match state.push_checked(&channel_id, envelope.id.clone(), canonical, is_guest) {
        Ok(subscribers) => (
            StatusCode::OK,
            Json(PushResponse {
                ok: true,
                id: envelope.id,
                subscribers,
            }),
        )
            .into_response(),
        Err(StoreError::Forbidden(msg)) => json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::NotFound(msg)) => json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Conflict(msg)) => json_error(StatusCode::CONFLICT, msg),
        Err(StoreError::PayloadTooLarge(msg)) => json_error(StatusCode::PAYLOAD_TOO_LARGE, msg),
    }
}

pub async fn pull_channel(
    State(state): State<Arc<AppState>>,
    Path(channel_id): Path<String>,
    Query(params): Query<HashMap<String, String>>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if !is_valid_channel_id(&channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    let is_guest = state.is_active_guest_channel(&channel_id);
    if !is_guest {
        if let Err(resp) = check_auth(&state, &headers, None) {
            return resp;
        }
    }

    let burn = matches!(params.get("burn").map(|s| s.as_str()), Some("1" | "true"));
    match state.pull_checked(&channel_id, burn, is_guest) {
        Ok(Some(json_str)) => (
            StatusCode::OK,
            [(header::CONTENT_TYPE, "application/json")],
            (*json_str).clone(),
        )
            .into_response(),
        Ok(None) => StatusCode::NO_CONTENT.into_response(),
        Err(StoreError::Forbidden(msg)) => json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::NotFound(msg)) => json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Conflict(msg)) => json_error(StatusCode::CONFLICT, msg),
        Err(StoreError::PayloadTooLarge(msg)) => json_error(StatusCode::PAYLOAD_TOO_LARGE, msg),
    }
}

pub async fn get_history(
    State(state): State<Arc<AppState>>,
    Path(channel_id): Path<String>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if !is_valid_channel_id(&channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    if let Err(resp) = check_auth(&state, &headers, None) {
        return resp;
    }
    match state.history(&channel_id) {
        Ok(items) => {
            let total_len: usize = items.iter().map(|s| s.len()).sum();
            let mut body = String::with_capacity(total_len + items.len() + 16);
            body.push_str("{\"items\":[");
            for (idx, item) in items.iter().enumerate() {
                if idx > 0 {
                    body.push(',');
                }
                body.push_str(item);
            }
            body.push_str("]}");
            (
                StatusCode::OK,
                [(header::CONTENT_TYPE, "application/json")],
                body,
            )
                .into_response()
        }
        Err(StoreError::Forbidden(msg)) => json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::NotFound(msg)) => json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Conflict(msg)) => json_error(StatusCode::CONFLICT, msg),
        Err(StoreError::PayloadTooLarge(msg)) => json_error(StatusCode::PAYLOAD_TOO_LARGE, msg),
    }
}

pub async fn delete_history_item(
    State(state): State<Arc<AppState>>,
    Path((channel_id, item_id)): Path<(String, String)>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if !is_valid_channel_id(&channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    if item_id.is_empty() || item_id.len() > 64 || !item_id.is_ascii() {
        return json_error(StatusCode::BAD_REQUEST, "invalid item_id");
    }
    if let Err(resp) = check_auth(&state, &headers, None) {
        return resp;
    }
    match state.delete_history_item(&channel_id, &item_id) {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(StoreError::Forbidden(msg)) => json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::NotFound(msg)) => json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Conflict(msg)) => json_error(StatusCode::CONFLICT, msg),
        Err(StoreError::PayloadTooLarge(msg)) => json_error(StatusCode::PAYLOAD_TOO_LARGE, msg),
    }
}

pub async fn clear_history(
    State(state): State<Arc<AppState>>,
    Path(channel_id): Path<String>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if !is_valid_channel_id(&channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    if let Err(resp) = check_auth(&state, &headers, None) {
        return resp;
    }
    match state.clear_history(&channel_id) {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(StoreError::Forbidden(msg)) => json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::NotFound(msg)) => json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Conflict(msg)) => json_error(StatusCode::CONFLICT, msg),
        Err(StoreError::PayloadTooLarge(msg)) => json_error(StatusCode::PAYLOAD_TOO_LARGE, msg),
    }
}

pub async fn create_guest(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
    body: Body,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if let Err(resp) = check_auth(&state, &headers, None) {
        return resp;
    }
    if let Err(resp) = check_json_content_type(&headers) {
        return resp;
    }
    let bytes = match read_body_bounded(body, state.config.max_guest_body_bytes).await {
        Ok(b) => b,
        Err(resp) => return resp,
    };

    let req: GuestCreateRequest = match serde_json::from_slice(&bytes) {
        Ok(r) => r,
        Err(_) => return json_error(StatusCode::BAD_REQUEST, "invalid guest create request"),
    };
    if !is_valid_channel_id(&req.channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    if let Some(ref env) = req.envelope {
        if let Err(msg) = env.validate() {
            return json_error(StatusCode::BAD_REQUEST, msg);
        }
    }

    let ttl = req.ttl_seconds.unwrap_or(600);
    match state.create_guest(req.channel_id.clone(), req.mode, ttl, req.envelope) {
        Ok((expires_at, owner_token)) => (
            StatusCode::CREATED,
            Json(GuestCreateResponse {
                ok: true,
                channel_id: req.channel_id,
                mode: req.mode,
                expires_at,
                owner_token,
            }),
        )
            .into_response(),
        Err(StoreError::Conflict(msg)) => json_error(StatusCode::CONFLICT, msg),
        Err(StoreError::Forbidden(msg)) => json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::NotFound(msg)) => json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::PayloadTooLarge(msg)) => json_error(StatusCode::PAYLOAD_TOO_LARGE, msg),
    }
}

pub async fn close_guest(
    State(state): State<Arc<AppState>>,
    Path(channel_id): Path<String>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if !is_valid_channel_id(&channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    let token = headers
        .get("x-airclipboard-owner-token")
        .and_then(|v| v.to_str().ok());
    match state.close_guest(&channel_id, token) {
        Ok(()) => StatusCode::NO_CONTENT.into_response(),
        Err(CloseError::Forbidden) => json_error(StatusCode::FORBIDDEN, "invalid owner token"),
        Err(CloseError::NotFound) => json_error(StatusCode::NOT_FOUND, "guest channel not found"),
    }
}

pub async fn ws_channel(
    State(state): State<Arc<AppState>>,
    Path(channel_id): Path<String>,
    Query(params): Query<HashMap<String, String>>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
    ws: WebSocketUpgrade,
) -> Response {
    let rate_key = match check_rate_limit(&state, &headers, addr) {
        Ok(k) => k,
        Err(resp) => return resp,
    };
    if !is_valid_channel_id(&channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    let owner_token = headers
        .get("x-airclipboard-owner-token")
        .and_then(|v| v.to_str().ok());
    let is_guest = state.is_active_guest_channel(&channel_id);
    if !is_guest {
        let query_token = params.get("token").map(|s| s.as_str());
        if let Err(resp) = check_auth(&state, &headers, query_token) {
            return resp;
        }
    }

    let Some(ws_guard) = state.try_acquire_ws() else {
        return json_error(
            StatusCode::SERVICE_UNAVAILABLE,
            "too many active websocket connections",
        );
    };

    let (cached, rx) = match state.subscribe(&channel_id, owner_token, is_guest) {
        Ok(pair) => pair,
        Err(StoreError::NotFound(msg)) => return json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Forbidden(msg)) => return json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::Conflict(msg)) => return json_error(StatusCode::CONFLICT, msg),
        Err(StoreError::PayloadTooLarge(msg)) => return json_error(StatusCode::PAYLOAD_TOO_LARGE, msg),
    };

    let state_clone = Arc::clone(&state);
    ws.max_message_size(MAX_BODY_BYTES)
        .on_upgrade(move |socket| {
            handle_ws(
                socket,
                state_clone,
                channel_id,
                is_guest,
                rate_key,
                cached,
                rx,
                ws_guard,
            )
        })
}

async fn send_with_timeout<S>(sender: &mut S, msg: Message) -> bool
where
    S: SinkExt<Message> + Unpin,
{
    matches!(
        tokio::time::timeout(WS_SEND_TIMEOUT, sender.send(msg)).await,
        Ok(Ok(()))
    )
}

#[allow(clippy::too_many_arguments)]
async fn handle_ws(
    socket: WebSocket,
    state: Arc<AppState>,
    channel_id: String,
    is_guest: bool,
    rate_key: RateKey,
    cached: Option<Arc<String>>,
    mut rx: tokio::sync::broadcast::Receiver<Arc<String>>,
    _ws_guard: WsConnectionGuard,
) {
    let (mut sender, mut receiver) = socket.split();

    if let Some(payload) = cached {
        if !send_with_timeout(&mut sender, Message::Text((*payload).clone())).await {
            return;
        }
    }

    let mut ping_interval = tokio::time::interval(Duration::from_secs(30));
    ping_interval.tick().await;
    let mut last_pong = Instant::now();

    loop {
        tokio::select! {
            msg = rx.recv() => {
                match msg {
                    Ok(payload) => {
                        if !send_with_timeout(&mut sender, Message::Text((*payload).clone())).await {
                            break;
                        }
                    }
                    Err(tokio::sync::broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(tokio::sync::broadcast::error::RecvError::Closed) => break,
                }
            }
            incoming = receiver.next() => {
                match incoming {
                    Some(Ok(Message::Text(text))) => {
                        // Guest WS is receive-only for the owner; disallow WS pushes so
                        // a racing frame cannot recreate a closed guest channel.
                        if is_guest {
                            continue;
                        }
                        if !state.rate_limiter.allow(rate_key) {
                            break;
                        }
                        if text.len() <= MAX_BODY_BYTES {
                            if let Ok(env) = serde_json::from_str::<WireEnvelope>(&text) {
                                if env.validate().is_ok() {
                                    if let Ok(canonical) = serde_json::to_string(&env) {
                                        let _ = state.push_checked(&channel_id, env.id, canonical, false);
                                    }
                                }
                            }
                        }
                    }
                    Some(Ok(Message::Ping(data))) => {
                        last_pong = Instant::now();
                        if !send_with_timeout(&mut sender, Message::Pong(data)).await {
                            break;
                        }
                    }
                    Some(Ok(Message::Pong(_))) => {
                        last_pong = Instant::now();
                    }
                    Some(Ok(Message::Close(_))) | None => break,
                    Some(Err(_)) => break,
                    _ => {}
                }
            }
            _ = ping_interval.tick() => {
                if last_pong.elapsed() > WS_PONG_TIMEOUT {
                    break;
                }
                if !send_with_timeout(&mut sender, Message::Ping(Vec::new())).await {
                    break;
                }
            }
        }
    }
}

pub async fn guest_index() -> Response {
    serve_asset("index.html")
}

pub async fn guest_asset(Path(path): Path<String>) -> Response {
    let clean = path.trim_start_matches('/');
    if clean.is_empty() {
        return serve_asset("index.html");
    }
    serve_asset(clean)
}

fn serve_asset(path: &str) -> Response {
    match WebAssets::get(path) {
        Some(content) => {
            let mime = mime_guess::from_path(path).first_or_octet_stream();
            (
                StatusCode::OK,
                [
                    (header::CONTENT_TYPE, mime.as_ref().to_string()),
                    (header::CACHE_CONTROL, "no-store, max-age=0".to_string()),
                    (
                        header::CONTENT_SECURITY_POLICY,
                        GUEST_CSP.to_string(),
                    ),
                    (header::X_FRAME_OPTIONS, "DENY".to_string()),
                    (header::X_CONTENT_TYPE_OPTIONS, "nosniff".to_string()),
                    (header::REFERRER_POLICY, "no-referrer".to_string()),
                    (
                        HeaderName::from_static("cross-origin-opener-policy"),
                        "same-origin".to_string(),
                    ),
                ],
                content.data.into_owned(),
            )
                .into_response()
        }
        None => StatusCode::NOT_FOUND.into_response(),
    }
}
