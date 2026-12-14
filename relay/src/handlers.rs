use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Arc;
use std::time::Duration;

use axum::body::Bytes;
use axum::extract::ws::{Message, WebSocket, WebSocketUpgrade};
use axum::extract::{ConnectInfo, Path, Query, State};
use axum::http::{header, HeaderMap, StatusCode};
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
use crate::state::{AppState, CloseError, StoreError};

#[derive(Embed)]
#[folder = "web/"]
struct WebAssets;

fn json_error(status: StatusCode, msg: impl Into<String>) -> Response {
    (status, Json(ErrorResponse { error: msg.into() })).into_response()
}

fn client_ip(headers: &HeaderMap, addr: Option<ConnectInfo<SocketAddr>>) -> String {
    if let Some(xff) = headers.get("x-forwarded-for").and_then(|v| v.to_str().ok()) {
        if let Some(first) = xff.split(',').next() {
            let trimmed = first.trim();
            if !trimmed.is_empty() {
                return trimmed.to_string();
            }
        }
    }
    addr.map(|c| c.0.ip().to_string())
        .unwrap_or_else(|| "local".to_string())
}

fn check_auth(
    state: &AppState,
    headers: &HeaderMap,
    query_token: Option<&str>,
) -> Result<(), Response> {
    let Some(expected) = state.config.auth_token.as_deref() else {
        return Ok(());
    };
    if let Some(auth) = headers
        .get(header::AUTHORIZATION)
        .and_then(|v| v.to_str().ok())
    {
        if let Some(tok) = auth.strip_prefix("Bearer ") {
            if tok == expected {
                return Ok(());
            }
        }
    }
    if let Some(tok) = query_token {
        if tok == expected {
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
) -> Result<(), Response> {
    let ip = client_ip(headers, addr);
    if !state.rate_limiter.allow(&ip) {
        return Err(json_error(
            StatusCode::TOO_MANY_REQUESTS,
            "rate limit exceeded",
        ));
    }
    Ok(())
}

pub async fn healthz() -> impl IntoResponse {
    Json(json!({ "status": "ok" }))
}

pub async fn push_channel(
    State(state): State<Arc<AppState>>,
    Path(channel_id): Path<String>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
    body: Bytes,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if !is_valid_channel_id(&channel_id) {
        return json_error(StatusCode::BAD_REQUEST, "invalid channel_id");
    }
    if !state.is_active_guest_channel(&channel_id) {
        if let Err(resp) = check_auth(&state, &headers, None) {
            return resp;
        }
    }
    if body.len() > MAX_BODY_BYTES {
        return json_error(
            StatusCode::PAYLOAD_TOO_LARGE,
            "payload exceeds 96 KiB limit",
        );
    }

    let envelope: WireEnvelope = match serde_json::from_slice(&body) {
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

    match state.push(&channel_id, envelope.id.clone(), canonical) {
        Ok(()) => (
            StatusCode::OK,
            Json(PushResponse {
                ok: true,
                id: envelope.id,
            }),
        )
            .into_response(),
        Err(StoreError::Forbidden(msg)) => json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::NotFound(msg)) => json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Conflict(msg)) => json_error(StatusCode::CONFLICT, msg),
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
    if !state.is_active_guest_channel(&channel_id) {
        if let Err(resp) = check_auth(&state, &headers, None) {
            return resp;
        }
    }

    let burn = matches!(params.get("burn").map(|s| s.as_str()), Some("1" | "true"));
    match state.pull(&channel_id, burn) {
        Ok(Some(json_str)) => (
            StatusCode::OK,
            [(header::CONTENT_TYPE, "application/json")],
            json_str,
        )
            .into_response(),
        Ok(None) => StatusCode::NO_CONTENT.into_response(),
        Err(StoreError::Forbidden(msg)) => json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::NotFound(msg)) => json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Conflict(msg)) => json_error(StatusCode::CONFLICT, msg),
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
            let body = format!("{{\"items\":[{}]}}", items.join(","));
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
    }
}

pub async fn create_guest(
    State(state): State<Arc<AppState>>,
    headers: HeaderMap,
    addr: Option<ConnectInfo<SocketAddr>>,
    body: Bytes,
) -> Response {
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
    if let Err(resp) = check_auth(&state, &headers, None) {
        return resp;
    }
    if body.len() > MAX_BODY_BYTES {
        return json_error(
            StatusCode::PAYLOAD_TOO_LARGE,
            "payload exceeds 96 KiB limit",
        );
    }

    let req: GuestCreateRequest = match serde_json::from_slice(&body) {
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
    if let Err(resp) = check_rate_limit(&state, &headers, addr) {
        return resp;
    }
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

    let (cached, rx) = match state.subscribe(&channel_id, owner_token, is_guest) {
        Ok(pair) => pair,
        Err(StoreError::NotFound(msg)) => return json_error(StatusCode::NOT_FOUND, msg),
        Err(StoreError::Forbidden(msg)) => return json_error(StatusCode::FORBIDDEN, msg),
        Err(StoreError::Conflict(msg)) => return json_error(StatusCode::CONFLICT, msg),
    };

    let state_clone = Arc::clone(&state);
    ws.max_message_size(MAX_BODY_BYTES)
        .on_upgrade(move |socket| handle_ws(socket, state_clone, channel_id, cached, rx))
}

async fn handle_ws(
    socket: WebSocket,
    state: Arc<AppState>,
    channel_id: String,
    cached: Option<String>,
    mut rx: tokio::sync::broadcast::Receiver<String>,
) {
    let (mut sender, mut receiver) = socket.split();

    if let Some(payload) = cached {
        if sender.send(Message::Text(payload)).await.is_err() {
            return;
        }
    }

    let mut ping_interval = tokio::time::interval(Duration::from_secs(30));
    ping_interval.tick().await;

    loop {
        tokio::select! {
            msg = rx.recv() => {
                match msg {
                    Ok(payload) => {
                        if sender.send(Message::Text(payload)).await.is_err() {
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
                        if text.len() <= MAX_BODY_BYTES {
                            if let Ok(env) = serde_json::from_str::<WireEnvelope>(&text) {
                                if env.validate().is_ok() {
                                    if let Ok(canonical) = serde_json::to_string(&env) {
                                        let _ = state.push(&channel_id, env.id, canonical);
                                    }
                                }
                            }
                        }
                    }
                    Some(Ok(Message::Ping(data))) => {
                        let _ = sender.send(Message::Pong(data)).await;
                    }
                    Some(Ok(Message::Close(_))) | None => break,
                    Some(Err(_)) => break,
                    _ => {}
                }
            }
            _ = ping_interval.tick() => {
                if sender.send(Message::Ping(Vec::new())).await.is_err() {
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
                ],
                content.data.into_owned(),
            )
                .into_response()
        }
        None => StatusCode::NOT_FOUND.into_response(),
    }
}
