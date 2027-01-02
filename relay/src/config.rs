use std::env;
use std::net::IpAddr;
use std::time::Duration;

pub const MAX_BODY_BYTES: usize = 8 * 1024 * 1024; // 8 MiB
pub const DEFAULT_MAX_CHANNEL_BYTES: usize = 32 * 1024 * 1024; // 32 MiB
pub const DEFAULT_MAX_TOTAL_BYTES: usize = 256 * 1024 * 1024; // 256 MiB
pub const DEFAULT_MAX_GUEST_BODY_BYTES: usize = 256 * 1024; // 256 KiB
pub const DEFAULT_MAX_WS_CONNECTIONS: usize = 1024;

#[derive(Debug, Clone)]
pub struct RelayConfig {
    pub bind_addr: String,
    pub default_ttl: Duration,
    pub max_channels: usize,
    pub max_history: usize,
    pub max_channel_bytes: usize,
    pub max_total_bytes: usize,
    pub max_guest_body_bytes: usize,
    pub max_ws_connections: usize,
    pub rate_limit_max: u32,
    pub rate_limit_window: Duration,
    pub auth_token: Option<String>,
    /// Explicitly trusted reverse-proxy IPs allowed to supply X-Forwarded-For.
    /// Empty by default so client-spoofed X-Forwarded-For headers are ignored.
    pub trusted_proxies: Vec<IpAddr>,
}

impl Default for RelayConfig {
    fn default() -> Self {
        Self {
            bind_addr: "0.0.0.0:47891".to_string(),
            default_ttl: Duration::from_secs(86_400),
            max_channels: 10_000,
            max_history: 50,
            max_channel_bytes: DEFAULT_MAX_CHANNEL_BYTES,
            max_total_bytes: DEFAULT_MAX_TOTAL_BYTES,
            max_guest_body_bytes: DEFAULT_MAX_GUEST_BODY_BYTES,
            max_ws_connections: DEFAULT_MAX_WS_CONNECTIONS,
            rate_limit_max: 60,
            rate_limit_window: Duration::from_secs(10),
            auth_token: None,
            trusted_proxies: Vec::new(),
        }
    }
}

impl RelayConfig {
    pub fn from_env() -> Self {
        let mut cfg = Self::default();
        if let Ok(v) = env::var("AIRCLIPBOARD_BIND") {
            if !v.trim().is_empty() {
                cfg.bind_addr = v;
            }
        } else if let Ok(v) = env::var("AIRCLIPBOARD_PORT") {
            if let Ok(port) = v.trim().parse::<u16>() {
                if port > 0 {
                    cfg.bind_addr = format!("0.0.0.0:{port}");
                }
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_TTL_SECONDS") {
            if let Ok(secs) = v.parse::<u64>() {
                if secs > 0 {
                    cfg.default_ttl = Duration::from_secs(secs.min(30 * 86_400));
                }
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_MAX_CHANNELS") {
            if let Ok(n) = v.parse::<usize>() {
                if n > 0 {
                    cfg.max_channels = n;
                }
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_MAX_HISTORY") {
            if let Ok(n) = v.parse::<usize>() {
                if n > 0 {
                    cfg.max_history = n;
                }
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_MAX_CHANNEL_BYTES") {
            if let Ok(n) = v.parse::<usize>() {
                if n > 0 {
                    cfg.max_channel_bytes = n;
                }
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_MAX_TOTAL_BYTES") {
            if let Ok(n) = v.parse::<usize>() {
                if n > 0 {
                    cfg.max_total_bytes = n;
                }
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_MAX_WS_CONNECTIONS") {
            if let Ok(n) = v.parse::<usize>() {
                if n > 0 {
                    cfg.max_ws_connections = n;
                }
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_RATE_LIMIT") {
            if let Ok(n) = v.parse::<u32>() {
                if n > 0 {
                    cfg.rate_limit_max = n;
                }
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_RELAY_TOKEN") {
            let trimmed = v.trim().to_string();
            if !trimmed.is_empty() {
                cfg.auth_token = Some(trimmed);
            }
        }
        if let Ok(v) = env::var("AIRCLIPBOARD_TRUSTED_PROXIES") {
            cfg.trusted_proxies = v
                .split(',')
                .filter_map(|s| s.trim().parse::<IpAddr>().ok())
                .collect();
        }
        cfg
    }
}
