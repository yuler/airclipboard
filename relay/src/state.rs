use std::collections::VecDeque;
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use dashmap::DashMap;
use sha2::{Digest, Sha256};
use tokio::sync::broadcast;

use crate::config::RelayConfig;
use crate::protocol::{GuestMode, WireEnvelope};
use crate::rate_limit::RateLimiter;

#[derive(Debug, Clone)]
pub struct GuestPolicy {
    pub mode: GuestMode,
    pub expires_at: Instant,
    pub expires_at_unix: u64,
    /// SHA-256 of the owner token; the token itself is never stored.
    pub owner_hash: [u8; 32],
}

fn hash_token(token: &str) -> [u8; 32] {
    Sha256::digest(token.as_bytes()).into()
}

fn ct_eq(a: &[u8; 32], b: &[u8; 32]) -> bool {
    a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y)) == 0
}

#[derive(Debug, Clone)]
pub struct StoredEnvelope {
    pub id: String,
    pub json: String,
    pub expires_at: Instant,
}

pub struct ChannelSlot {
    pub latest: Option<String>, // serialized WireEnvelope JSON
    pub history: VecDeque<StoredEnvelope>,
    pub expires_at: Instant,
    pub last_accessed: Instant,
    pub guest: Option<GuestPolicy>,
    pub tx: broadcast::Sender<String>,
}

impl ChannelSlot {
    fn new(expires_at: Instant, guest: Option<GuestPolicy>) -> Self {
        let (tx, _) = broadcast::channel(64);
        let now = Instant::now();
        Self {
            latest: None,
            history: VecDeque::new(),
            expires_at,
            last_accessed: now,
            guest,
            tx,
        }
    }

    fn prune_history(&mut self, now: Instant) {
        self.history.retain(|item| now < item.expires_at);
    }

    fn history_bytes(&self) -> usize {
        self.history.iter().map(|item| item.json.len()).sum()
    }

    fn is_expired(&self, now: Instant) -> bool {
        if let Some(ref g) = self.guest {
            if now >= g.expires_at {
                return true;
            }
        }
        now >= self.expires_at
    }
}

#[derive(Debug)]
pub enum StoreError {
    Forbidden(&'static str),
    NotFound(&'static str),
    Conflict(&'static str),
}

#[derive(Debug, PartialEq, Eq)]
pub enum CloseError {
    Forbidden,
    NotFound,
}

pub struct AppState {
    pub config: RelayConfig,
    pub channels: DashMap<String, ChannelSlot>,
    pub rate_limiter: RateLimiter,
}

impl AppState {
    pub fn new(config: RelayConfig) -> Arc<Self> {
        let rate_limiter = RateLimiter::new(config.rate_limit_max, config.rate_limit_window);
        Arc::new(Self {
            config,
            channels: DashMap::new(),
            rate_limiter,
        })
    }

    pub fn is_active_guest_channel(&self, channel_id: &str) -> bool {
        let now = Instant::now();
        match self.channels.get(channel_id) {
            Some(slot) => slot.guest.as_ref().is_some_and(|g| now < g.expires_at),
            None => false,
        }
    }

    fn ensure_capacity(&self, channel_id: &str) {
        if self.channels.contains_key(channel_id) || self.channels.len() < self.config.max_channels
        {
            return;
        }
        self.sweep_expired();
        if self.channels.len() < self.config.max_channels {
            return;
        }
        // Evict the least recently accessed channel without active WS subscribers first,
        // or globally oldest if all have subscribers.
        let mut oldest: Option<(String, Instant)> = None;
        for entry in self.channels.iter() {
            let candidate = (entry.key().clone(), entry.value().last_accessed);
            match &oldest {
                None => oldest = Some(candidate),
                Some((_, ts)) if candidate.1 < *ts => oldest = Some(candidate),
                _ => {}
            }
        }
        if let Some((key, _)) = oldest {
            self.channels.remove(&key);
        }
    }

    pub fn create_guest(
        &self,
        channel_id: String,
        mode: GuestMode,
        ttl_seconds: u64,
        initial_envelope: Option<WireEnvelope>,
    ) -> Result<(u64, String), StoreError> {
        let now = Instant::now();
        if let Some(existing) = self.channels.get(&channel_id) {
            if !existing.is_expired(now) {
                return Err(StoreError::Conflict("channel already exists"));
            }
        }
        self.ensure_capacity(&channel_id);

        let ttl = Duration::from_secs(ttl_seconds.clamp(30, 3600));
        let expires_at = now + ttl;
        let expires_at_unix = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap_or_default()
            .as_secs()
            + ttl.as_secs();

        let mut raw = [0u8; 32];
        getrandom::getrandom(&mut raw)
            .map_err(|_| StoreError::Conflict("random source unavailable"))?;
        let owner_token = URL_SAFE_NO_PAD.encode(raw);

        let mut slot = ChannelSlot::new(
            expires_at,
            Some(GuestPolicy {
                mode,
                expires_at,
                expires_at_unix,
                owner_hash: hash_token(&owner_token),
            }),
        );
        if let Some(env) = initial_envelope {
            slot.latest = serde_json::to_string(&env).ok();
        }
        self.channels.insert(channel_id, slot);
        Ok((expires_at_unix, owner_token))
    }

    /// Close a Guest Channel: remove the slot (dropping the broadcast sender ends
    /// every WebSocket subscriber). Expired, Burned, unknown and non-guest slots
    /// are all reported as `NotFound`.
    pub fn close_guest(&self, channel_id: &str, token: Option<&str>) -> Result<(), CloseError> {
        let now = Instant::now();
        let expected = {
            let Some(slot) = self.channels.get(channel_id) else {
                return Err(CloseError::NotFound);
            };
            match slot.guest {
                Some(ref g) if !slot.is_expired(now) => g.owner_hash,
                _ => return Err(CloseError::NotFound),
            }
        };
        let Some(token) = token else {
            return Err(CloseError::Forbidden);
        };
        if !ct_eq(&expected, &hash_token(token)) {
            return Err(CloseError::Forbidden);
        }
        // Remove only if still the same guest slot we verified.
        match self.channels.remove_if(channel_id, |_, slot| {
            slot.guest
                .as_ref()
                .is_some_and(|g| g.owner_hash == expected)
        }) {
            Some(_) => Ok(()),
            None => Err(CloseError::NotFound),
        }
    }

    pub fn push(
        &self,
        channel_id: &str,
        id: String,
        envelope_json: String,
    ) -> Result<usize, StoreError> {
        let now = Instant::now();
        self.ensure_capacity(channel_id);

        let mut entry = self
            .channels
            .entry(channel_id.to_string())
            .or_insert_with(|| ChannelSlot::new(now + self.config.default_ttl, None));

        // If previously expired, reset to a normal channel slot (guest channels do not auto-revive).
        if entry.is_expired(now) {
            if entry.guest.is_some() {
                drop(entry);
                self.channels.remove(channel_id);
                return Err(StoreError::NotFound("guest channel expired"));
            }
            entry.latest = None;
            entry.history.clear();
        }

        if let Some(ref g) = entry.guest {
            if g.mode == GuestMode::ReadOnce && entry.latest.is_some() {
                return Err(StoreError::Forbidden(
                    "read-once guest channel already populated",
                ));
            }
            entry.expires_at = g.expires_at;
        } else {
            let item_exp = now + self.config.default_ttl;
            entry.expires_at = item_exp;
            entry.prune_history(now);
            entry.history.retain(|item| item.id != id);
            entry.history.push_front(StoredEnvelope {
                id,
                json: envelope_json.clone(),
                expires_at: item_exp,
            });
            while entry.history.len() > self.config.max_history {
                entry.history.pop_back();
            }
            while entry.history.len() > 1 && entry.history_bytes() > self.config.max_channel_bytes {
                entry.history.pop_back();
            }
        }

        entry.last_accessed = now;
        entry.latest = Some(envelope_json.clone());
        let subscribers = entry.tx.send(envelope_json).unwrap_or(0);
        Ok(subscribers)
    }

    pub fn history(&self, channel_id: &str) -> Result<Vec<String>, StoreError> {
        let now = Instant::now();
        let mut entry = match self.channels.get_mut(channel_id) {
            Some(e) => e,
            None => return Ok(Vec::new()),
        };
        if entry.guest.is_some() {
            return Err(StoreError::Forbidden(
                "history is not available on guest channels",
            ));
        }
        if entry.is_expired(now) {
            drop(entry);
            self.channels.remove(channel_id);
            return Ok(Vec::new());
        }
        entry.prune_history(now);
        entry.last_accessed = now;
        Ok(entry.history.iter().map(|e| e.json.clone()).collect())
    }

    pub fn delete_history_item(&self, channel_id: &str, item_id: &str) -> Result<(), StoreError> {
        let now = Instant::now();
        let Some(mut entry) = self.channels.get_mut(channel_id) else {
            return Ok(());
        };
        if entry.guest.is_some() {
            return Err(StoreError::Forbidden(
                "history delete is not available on guest channels",
            ));
        }
        entry.prune_history(now);
        entry.history.retain(|e| e.id != item_id);
        entry.latest = entry.history.front().map(|e| e.json.clone());
        entry.last_accessed = now;
        Ok(())
    }

    pub fn clear_history(&self, channel_id: &str) -> Result<(), StoreError> {
        let now = Instant::now();
        let Some(mut entry) = self.channels.get_mut(channel_id) else {
            return Ok(());
        };
        if entry.guest.is_some() {
            return Err(StoreError::Forbidden(
                "history clear is not available on guest channels",
            ));
        }
        entry.history.clear();
        entry.latest = None;
        entry.last_accessed = now;
        Ok(())
    }

    pub fn pull(&self, channel_id: &str, burn: bool) -> Result<Option<String>, StoreError> {
        let now = Instant::now();
        let mut destroy_after = false;
        let result = {
            let mut entry = match self.channels.get_mut(channel_id) {
                Some(e) => e,
                None => return Ok(None),
            };
            if entry.is_expired(now) {
                let was_guest = entry.guest.is_some();
                drop(entry);
                self.channels.remove(channel_id);
                if was_guest {
                    return Err(StoreError::NotFound("guest channel expired"));
                }
                return Ok(None);
            }
            entry.last_accessed = now;

            if let Some(ref g) = entry.guest {
                match g.mode {
                    GuestMode::WriteOnly => {
                        return Err(StoreError::Forbidden("guest channel is write-only"));
                    }
                    GuestMode::ReadOnce => {
                        let data = entry.latest.take();
                        if data.is_some() {
                            destroy_after = true;
                        }
                        data
                    }
                }
            } else if burn {
                entry.latest.take()
            } else {
                entry.latest.clone()
            }
        };

        if destroy_after {
            self.channels.remove(channel_id);
        }
        Ok(result)
    }

    pub fn subscribe(
        &self,
        channel_id: &str,
        owner_token: Option<&str>,
        guest_only: bool,
    ) -> Result<(Option<String>, broadcast::Receiver<String>), StoreError> {
        let now = Instant::now();
        if guest_only {
            let mut entry = match self.channels.get_mut(channel_id) {
                Some(e) => e,
                None => return Err(StoreError::NotFound("guest channel not found")),
            };
            if entry.is_expired(now) {
                let was_guest = entry.guest.is_some();
                drop(entry);
                if was_guest {
                    self.channels.remove(channel_id);
                }
                return Err(StoreError::NotFound("guest channel expired"));
            }
            let Some(ref g) = entry.guest else {
                return Err(StoreError::NotFound("guest channel not found"));
            };
            if !owner_token.is_some_and(|t| ct_eq(&g.owner_hash, &hash_token(t))) {
                return Err(StoreError::Forbidden("invalid owner token"));
            }
            entry.last_accessed = now;
            let cached = entry.latest.clone();
            let rx = entry.tx.subscribe();
            return Ok((cached, rx));
        }

        self.ensure_capacity(channel_id);

        let mut entry = self
            .channels
            .entry(channel_id.to_string())
            .or_insert_with(|| ChannelSlot::new(now + self.config.default_ttl, None));

        if entry.is_expired(now) {
            if entry.guest.is_some() {
                drop(entry);
                self.channels.remove(channel_id);
                return Err(StoreError::NotFound("guest channel expired"));
            }
            entry.latest = None;
            entry.expires_at = now + self.config.default_ttl;
        }

        if let Some(ref g) = entry.guest {
            if !owner_token.is_some_and(|t| ct_eq(&g.owner_hash, &hash_token(t))) {
                return Err(StoreError::Forbidden("invalid owner token"));
            }
        }

        entry.last_accessed = now;
        let cached = entry.latest.clone();
        let rx = entry.tx.subscribe();
        Ok((cached, rx))
    }

    pub fn sweep_expired(&self) {
        let now = Instant::now();
        self.channels.retain(|_, slot| {
            let expired = slot.is_expired(now);
            if expired && slot.guest.is_some() {
                return false;
            }
            // Keep non-guest slot if it still has active WS subscribers; just clear stale payload.
            if expired {
                if slot.tx.receiver_count() > 0 {
                    slot.latest = None;
                    slot.history.clear();
                    return true;
                }
                return false;
            }
            slot.prune_history(now);
            true
        });
        self.rate_limiter.sweep();
    }
}
