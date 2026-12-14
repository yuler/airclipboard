pub mod config;
pub mod handlers;
pub mod protocol;
pub mod rate_limit;
pub mod state;

use std::sync::Arc;

use axum::extract::DefaultBodyLimit;
use axum::routing::{delete, get, post};
use axum::Router;

use crate::config::MAX_BODY_BYTES;
use crate::state::AppState;

pub fn build_router(state: Arc<AppState>) -> Router {
    Router::new()
        .route("/healthz", get(handlers::healthz))
        .route(
            "/v1/channels/:channel_id",
            post(handlers::push_channel).get(handlers::pull_channel),
        )
        .route(
            "/v1/channels/:channel_id/history",
            get(handlers::get_history).delete(handlers::clear_history),
        )
        .route(
            "/v1/channels/:channel_id/history/:item_id",
            delete(handlers::delete_history_item),
        )
        .route("/v1/channels/:channel_id/ws", get(handlers::ws_channel))
        .route("/v1/guest", post(handlers::create_guest))
        .route("/v1/guest/:channel_id", delete(handlers::close_guest))
        .route("/guest", get(handlers::guest_index))
        .route("/guest/", get(handlers::guest_index))
        .route("/guest/*path", get(handlers::guest_asset))
        .layer(DefaultBodyLimit::max(MAX_BODY_BYTES + 1024))
        .with_state(state)
}
