use std::net::IpAddr;
use std::sync::atomic::{AtomicU64, Ordering};
use std::time::{Duration, Instant};

use dashmap::DashMap;

const DEFAULT_MAX_BUCKETS: usize = 65_536;

/// Compact IP key: IPv4 exact, IPv6 normalized to /64 prefix to limit
/// per-subnet bucket explosion.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash)]
pub enum RateKey {
    V4([u8; 4]),
    V6Prefix([u8; 8]),
    Local,
}

impl RateKey {
    pub fn from_ip(ip: IpAddr) -> Self {
        match ip {
            IpAddr::V4(v4) => Self::V4(v4.octets()),
            IpAddr::V6(v6) => {
                if let Some(v4) = v6.to_ipv4_mapped() {
                    Self::V4(v4.octets())
                } else {
                    let octs = v6.octets();
                    let mut prefix = [0u8; 8];
                    prefix.copy_from_slice(&octs[..8]);
                    Self::V6Prefix(prefix)
                }
            }
        }
    }
}

struct Bucket {
    count: u32,
    window_start: Instant,
}

pub struct RateLimiter {
    max_requests: u32,
    window: Duration,
    max_buckets: usize,
    started_at: Instant,
    last_sweep_ms: AtomicU64,
    buckets: DashMap<RateKey, Bucket>,
}

impl RateLimiter {
    pub fn new(max_requests: u32, window: Duration) -> Self {
        Self::with_capacity(max_requests, window, DEFAULT_MAX_BUCKETS)
    }

    pub fn with_capacity(max_requests: u32, window: Duration, max_buckets: usize) -> Self {
        Self {
            max_requests,
            window,
            max_buckets: max_buckets.max(1),
            started_at: Instant::now(),
            last_sweep_ms: AtomicU64::new(0),
            buckets: DashMap::new(),
        }
    }

    pub fn allow(&self, key: RateKey) -> bool {
        let now = Instant::now();
        if !self.buckets.contains_key(&key) && self.buckets.len() >= self.max_buckets {
            self.maybe_sweep(now);
            if self.buckets.len() >= self.max_buckets {
                // Fail closed under bucket table saturation so pre-auth floods cannot OOM.
                return false;
            }
        }
        let mut entry = self.buckets.entry(key).or_insert_with(|| Bucket {
            count: 0,
            window_start: now,
        });
        if now.duration_since(entry.window_start) >= self.window {
            entry.window_start = now;
            entry.count = 0;
        }
        if entry.count >= self.max_requests {
            return false;
        }
        entry.count += 1;
        true
    }

    fn maybe_sweep(&self, now: Instant) {
        let elapsed_ms = now.duration_since(self.started_at).as_millis() as u64;
        let prev = self.last_sweep_ms.load(Ordering::Relaxed);
        if elapsed_ms.saturating_sub(prev) >= 1000
            && self
                .last_sweep_ms
                .compare_exchange(prev, elapsed_ms, Ordering::Relaxed, Ordering::Relaxed)
                .is_ok()
        {
            self.sweep();
        }
    }

    pub fn sweep(&self) {
        let now = Instant::now();
        self.buckets
            .retain(|_, b| now.duration_since(b.window_start) < self.window * 2);
    }

    pub fn len(&self) -> usize {
        self.buckets.len()
    }

    pub fn is_empty(&self) -> bool {
        self.buckets.is_empty()
    }
}
