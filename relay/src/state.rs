use std::collections::VecDeque;
use std::sync::atomic::{AtomicU64, AtomicUsize, Ordering};
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use base64::engine::general_purpose::URL_SAFE_NO_PAD;
use base64::Engine;
use dashmap::mapref::entry::Entry;
use dashmap::DashMap;
use sha2::{Digest, Sha256};
use tokio::sync::broadcast;

use crate::config::RelayConfig;
use crate::protocol::{GuestMode, WireEnvelope};
use crate::rate_limit::RateLimiter;

const BROADCAST_CAPACITY: usize = 16;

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
    let diff = a.iter().zip(b).fold(0u8, |acc, (x, y)| acc | (x ^ y));
    std::hint::black_box(diff) == 0
}

#[derive(Debug, Clone)]
pub struct StoredEnvelope {
    pub id: String,
    pub json: Arc<String>,
    pub expires_at: Instant,
}

pub struct ChannelSlot {
    pub latest: Option<Arc<String>>, // serialized WireEnvelope JSON
    pub history: VecDeque<StoredEnvelope>,
    pub expires_at: Instant,
    pub last_accessed: Instant,
    pub guest: Option<GuestPolicy>,
    pub tx: broadcast::Sender<Arc<String>>,
}

impl ChannelSlot {
    fn new(expires_at: Instant, guest: Option<GuestPolicy>) -> Self {
        let (tx, _) = broadcast::channel(BROADCAST_CAPACITY);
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

    fn prune_history(&mut self, now: Instant) -> usize {
        let before = self.stored_bytes();
        self.history.retain(|item| now < item.expires_at);
        before.saturating_sub(self.stored_bytes())
    }

    fn history_bytes(&self) -> usize {
        self.history.iter().map(|item| item.json.len()).sum()
    }

    fn stored_bytes(&self) -> usize {
        let hist = self.history_bytes();
        if hist > 0 {
            hist
        } else {
            self.latest.as_ref().map_or(0, |s| s.len())
        }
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
    PayloadTooLarge(&'static str),
}

#[derive(Debug, PartialEq, Eq)]
pub enum CloseError {
    Forbidden,
    NotFound,
}

pub struct WsConnectionGuard {
    state: Arc<AppState>,
}

impl Drop for WsConnectionGuard {
    fn drop(&mut self) {
        self.state.active_ws.fetch_sub(1, Ordering::Relaxed);
    }
}

pub type Subscription = (Option<Arc<String>>, broadcast::Receiver<Arc<String>>);

pub struct AppState {
    pub config: RelayConfig,
    auth_token_hash: Option<[u8; 32]>,
    pub channels: DashMap<String, ChannelSlot>,
    pub rate_limiter: RateLimiter,
    total_bytes: AtomicUsize,
    active_ws: AtomicUsize,
    started_at: Instant,
    last_sweep_ms: AtomicU64,
}

impl AppState {
    pub fn new(config: RelayConfig) -> Arc<Self> {
        let auth_token_hash = config.auth_token.as_deref().map(hash_token);
        let rate_limiter = RateLimiter::new(config.rate_limit_max, config.rate_limit_window);
        Arc::new(Self {
            config,
            auth_token_hash,
            channels: DashMap::new(),
            rate_limiter,
            total_bytes: AtomicUsize::new(0),
            active_ws: AtomicUsize::new(0),
            started_at: Instant::now(),
            last_sweep_ms: AtomicU64::new(0),
        })
    }

    pub fn verify_auth_token(&self, token: &str) -> bool {
        let Some(ref expected) = self.auth_token_hash else {
            return true;
        };
        ct_eq(expected, &hash_token(token))
    }

    pub fn try_acquire_ws(self: &Arc<Self>) -> Option<WsConnectionGuard> {
        let max = self.config.max_ws_connections;
        let mut current = self.active_ws.load(Ordering::Relaxed);
        loop {
            if current >= max {
                return None;
            }
            match self.active_ws.compare_exchange_weak(
                current,
                current + 1,
                Ordering::Relaxed,
                Ordering::Relaxed,
            ) {
                Ok(_) => {
                    return Some(WsConnectionGuard {
                        state: Arc::clone(self),
                    });
                }
                Err(next) => current = next,
            }
        }
    }

    pub fn total_stored_bytes(&self) -> usize {
        self.total_bytes.load(Ordering::Relaxed)
    }

    fn adjust_total_bytes(&self, before: usize, after: usize) {
        if after > before {
            self.total_bytes.fetch_add(after - before, Ordering::Relaxed);
        } else if before > after {
            let delta = before - after;
            let mut cur = self.total_bytes.load(Ordering::Relaxed);
            loop {
                let next = cur.saturating_sub(delta);
                match self.total_bytes.compare_exchange_weak(
                    cur,
                    next,
                    Ordering::Relaxed,
                    Ordering::Relaxed,
                ) {
                    Ok(_) => break,
                    Err(observed) => cur = observed,
                }
            }
        }
    }

    pub fn is_active_guest_channel(&self, channel_id: &str) -> bool {
        let now = Instant::now();
        match self.channels.get(channel_id) {
            Some(slot) => slot.guest.as_ref().is_some_and(|g| now < g.expires_at),
            None => false,
        }
    }

    fn maybe_sweep_expired(&self) {
        let elapsed_ms = Instant::now().duration_since(self.started_at).as_millis() as u64;
        let prev = self.last_sweep_ms.load(Ordering::Relaxed);
        if elapsed_ms.saturating_sub(prev) >= 1000
            && self
                .last_sweep_ms
                .compare_exchange(prev, elapsed_ms, Ordering::Relaxed, Ordering::Relaxed)
                .is_ok()
        {
            self.sweep_expired();
        }
    }

    fn evict_one_channel(&self, exclude_key: &str) -> bool {
        // Prefer evicting the least recently accessed channel without active WS
        // subscribers first; fall back to globally oldest only if all have subscribers.
        let mut oldest_idle: Option<(String, Instant)> = None;
        let mut oldest_any: Option<(String, Instant)> = None;

        for entry in self.channels.iter() {
            let key = entry.key();
            if key == exclude_key {
                continue;
            }
            let ts = entry.value().last_accessed;
            let is_idle = entry.value().tx.receiver_count() == 0;
            if is_idle {
                match &oldest_idle {
                    None => oldest_idle = Some((key.clone(), ts)),
                    Some((_, best)) if ts < *best => oldest_idle = Some((key.clone(), ts)),
                    _ => {}
                }
            }
            match &oldest_any {
                None => oldest_any = Some((key.clone(), ts)),
                Some((_, best)) if ts < *best => oldest_any = Some((key.clone(), ts)),
                _ => {}
            }
        }

        if let Some((key, _)) = oldest_idle.or(oldest_any) {
            if let Some((_, removed)) = self.channels.remove(&key) {
                self.adjust_total_bytes(removed.stored_bytes(), 0);
                return true;
            }
        }
        false
    }

    fn ensure_capacity(&self, channel_id: &str, incoming_bytes: usize) {
        let need_channel_slot = !self.channels.contains_key(channel_id)
            && self.channels.len() >= self.config.max_channels;
        let need_memory = self.total_bytes.load(Ordering::Relaxed) + incoming_bytes
            > self.config.max_total_bytes;

        if !need_channel_slot && !need_memory {
            return;
        }
        self.maybe_sweep_expired();

        if !self.channels.contains_key(channel_id)
            && self.channels.len() >= self.config.max_channels
        {
            self.evict_one_channel(channel_id);
        }

        // Evict up to 16 channels to keep global memory within budget.
        for _ in 0..16 {
            if self.total_bytes.load(Ordering::Relaxed) + incoming_bytes
                <= self.config.max_total_bytes
            {
                break;
            }
            if !self.evict_one_channel(channel_id) {
                break;
            }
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
        let initial_json = match initial_envelope {
            Some(env) => {
                let s = serde_json::to_string(&env)
                    .map_err(|_| StoreError::Conflict("serialization error"))?;
                if s.len() > self.config.max_guest_body_bytes {
                    return Err(StoreError::PayloadTooLarge(
                        "guest payload exceeds size limit",
                    ));
                }
                Some(Arc::new(s))
            }
            None => None,
        };
        let incoming = initial_json.as_ref().map_or(0, |s| s.len());
        self.ensure_capacity(&channel_id, incoming);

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
        slot.latest = initial_json;
        let new_bytes = slot.stored_bytes();

        // Atomic check-and-insert under the DashMap shard write lock.
        match self.channels.entry(channel_id) {
            Entry::Occupied(mut occ) => {
                if !occ.get().is_expired(now) {
                    return Err(StoreError::Conflict("channel already exists"));
                }
                let old_bytes = occ.get().stored_bytes();
                occ.insert(slot);
                self.adjust_total_bytes(old_bytes, new_bytes);
            }
            Entry::Vacant(vac) => {
                vac.insert(slot);
                self.adjust_total_bytes(0, new_bytes);
            }
        }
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
            Some((_, removed)) => {
                self.adjust_total_bytes(removed.stored_bytes(), 0);
                Ok(())
            }
            None => Err(CloseError::NotFound),
        }
    }

    pub fn push(
        &self,
        channel_id: &str,
        id: String,
        envelope_json: String,
    ) -> Result<usize, StoreError> {
        self.push_checked(channel_id, id, envelope_json, false)
    }

    pub fn push_checked(
        &self,
        channel_id: &str,
        id: String,
        envelope_json: String,
        guest_only: bool,
    ) -> Result<usize, StoreError> {
        let now = Instant::now();
        let payload = Arc::new(envelope_json);
        self.ensure_capacity(channel_id, payload.len());

        if guest_only {
            return match self.channels.entry(channel_id.to_string()) {
                Entry::Vacant(_) => Err(StoreError::NotFound("guest channel not found")),
                Entry::Occupied(mut occ) => {
                    if occ.get().guest.is_none() {
                        return Err(StoreError::NotFound("guest channel not found"));
                    }
                    if occ.get().is_expired(now) {
                        let removed = occ.remove();
                        self.adjust_total_bytes(removed.stored_bytes(), 0);
                        return Err(StoreError::NotFound("guest channel expired"));
                    }
                    if payload.len() > self.config.max_guest_body_bytes {
                        return Err(StoreError::PayloadTooLarge(
                            "guest payload exceeds size limit",
                        ));
                    }
                    let slot = occ.get_mut();
                    let g = slot.guest.as_ref().unwrap();
                    if g.mode == GuestMode::ReadOnce && slot.latest.is_some() {
                        return Err(StoreError::Forbidden(
                            "read-once guest channel already populated",
                        ));
                    }
                    let before = slot.stored_bytes();
                    slot.expires_at = g.expires_at;
                    slot.last_accessed = now;
                    slot.latest = Some(Arc::clone(&payload));
                    let after = slot.stored_bytes();
                    self.adjust_total_bytes(before, after);
                    let subscribers = slot.tx.send(payload).unwrap_or(0);
                    Ok(subscribers)
                }
            };
        }

        match self.channels.entry(channel_id.to_string()) {
            Entry::Vacant(vac) => {
                let mut slot = ChannelSlot::new(now + self.config.default_ttl, None);
                let item_exp = now + self.config.default_ttl;
                slot.history.push_front(StoredEnvelope {
                    id,
                    json: Arc::clone(&payload),
                    expires_at: item_exp,
                });
                slot.last_accessed = now;
                slot.latest = Some(Arc::clone(&payload));
                let after = slot.stored_bytes();
                let subscribers = slot.tx.send(payload).unwrap_or(0);
                vac.insert(slot);
                self.adjust_total_bytes(0, after);
                Ok(subscribers)
            }
            Entry::Occupied(mut occ) => {
                if occ.get().is_expired(now) {
                    if occ.get().guest.is_some() {
                        let removed = occ.remove();
                        self.adjust_total_bytes(removed.stored_bytes(), 0);
                        return Err(StoreError::NotFound("guest channel expired"));
                    }
                    let slot = occ.get_mut();
                    let before = slot.stored_bytes();
                    slot.latest = None;
                    slot.history.clear();
                    self.adjust_total_bytes(before, 0);
                }

                let slot = occ.get_mut();
                let before = slot.stored_bytes();
                if let Some(ref g) = slot.guest {
                    if payload.len() > self.config.max_guest_body_bytes {
                        return Err(StoreError::PayloadTooLarge(
                            "guest payload exceeds size limit",
                        ));
                    }
                    if g.mode == GuestMode::ReadOnce && slot.latest.is_some() {
                        return Err(StoreError::Forbidden(
                            "read-once guest channel already populated",
                        ));
                    }
                    slot.expires_at = g.expires_at;
                } else {
                    let item_exp = now + self.config.default_ttl;
                    slot.expires_at = item_exp;
                    slot.prune_history(now);
                    slot.history.retain(|item| item.id != id);
                    slot.history.push_front(StoredEnvelope {
                        id,
                        json: Arc::clone(&payload),
                        expires_at: item_exp,
                    });
                    while slot.history.len() > self.config.max_history {
                        slot.history.pop_back();
                    }
                    while slot.history.len() > 1
                        && slot.history_bytes() > self.config.max_channel_bytes
                    {
                        slot.history.pop_back();
                    }
                }

                slot.last_accessed = now;
                slot.latest = Some(Arc::clone(&payload));
                let after = slot.stored_bytes();
                self.adjust_total_bytes(before, after);
                let subscribers = slot.tx.send(payload).unwrap_or(0);
                Ok(subscribers)
            }
        }
    }

    pub fn history(&self, channel_id: &str) -> Result<Vec<Arc<String>>, StoreError> {
        let now = Instant::now();
        match self.channels.entry(channel_id.to_string()) {
            Entry::Vacant(_) => Ok(Vec::new()),
            Entry::Occupied(mut occ) => {
                if occ.get().guest.is_some() {
                    return Err(StoreError::Forbidden(
                        "history is not available on guest channels",
                    ));
                }
                if occ.get().is_expired(now) {
                    let removed = occ.remove();
                    self.adjust_total_bytes(removed.stored_bytes(), 0);
                    return Ok(Vec::new());
                }
                let slot = occ.get_mut();
                let pruned = slot.prune_history(now);
                self.adjust_total_bytes(pruned, 0);
                slot.last_accessed = now;
                Ok(slot.history.iter().map(|e| Arc::clone(&e.json)).collect())
            }
        }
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
        let before = entry.stored_bytes();
        entry.prune_history(now);
        entry.history.retain(|e| e.id != item_id);
        entry.latest = entry.history.front().map(|e| Arc::clone(&e.json));
        entry.last_accessed = now;
        let after = entry.stored_bytes();
        self.adjust_total_bytes(before, after);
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
        let before = entry.stored_bytes();
        entry.history.clear();
        entry.latest = None;
        entry.last_accessed = now;
        self.adjust_total_bytes(before, 0);
        Ok(())
    }

    pub fn pull(&self, channel_id: &str, burn: bool) -> Result<Option<Arc<String>>, StoreError> {
        self.pull_checked(channel_id, burn, false)
    }

    pub fn pull_checked(
        &self,
        channel_id: &str,
        burn: bool,
        guest_only: bool,
    ) -> Result<Option<Arc<String>>, StoreError> {
        let now = Instant::now();
        match self.channels.entry(channel_id.to_string()) {
            Entry::Vacant(_) => {
                if guest_only {
                    Err(StoreError::NotFound("guest channel not found"))
                } else {
                    Ok(None)
                }
            }
            Entry::Occupied(mut occ) => {
                if guest_only && occ.get().guest.is_none() {
                    return Err(StoreError::NotFound("guest channel not found"));
                }
                if occ.get().is_expired(now) {
                    let was_guest = occ.get().guest.is_some();
                    let removed = occ.remove();
                    self.adjust_total_bytes(removed.stored_bytes(), 0);
                    if was_guest || guest_only {
                        return Err(StoreError::NotFound("guest channel expired"));
                    }
                    return Ok(None);
                }

                let guest_mode = occ.get().guest.as_ref().map(|g| g.mode);
                if let Some(mode) = guest_mode {
                    match mode {
                        GuestMode::WriteOnly => {
                            return Err(StoreError::Forbidden("guest channel is write-only"));
                        }
                        GuestMode::ReadOnce => {
                            let slot = occ.get_mut();
                            slot.last_accessed = now;
                            let data = slot.latest.take();
                            if data.is_some() {
                                // Atomically remove the burned read-once channel while holding
                                // the shard write lock to prevent post-burn POST/GET races.
                                let removed = occ.remove();
                                let old = removed.stored_bytes() + data.as_ref().map_or(0, |d| d.len());
                                self.adjust_total_bytes(old, 0);
                            }
                            return Ok(data);
                        }
                    }
                }

                let slot = occ.get_mut();
                slot.last_accessed = now;
                if burn {
                    let before = slot.stored_bytes();
                    let taken = slot.latest.take();
                    if let Some(ref burned) = taken {
                        // Also remove the burned envelope from history so GET /history
                        // cannot still return it or resurrect it on delete_history_item.
                        if slot.history.front().is_some_and(|f| Arc::ptr_eq(&f.json, burned) || f.json.as_str() == burned.as_str()) {
                            slot.history.pop_front();
                        }
                    }
                    let after = slot.stored_bytes();
                    self.adjust_total_bytes(before, after);
                    Ok(taken)
                } else {
                    Ok(slot.latest.clone())
                }
            }
        }
    }

    pub fn subscribe(
        &self,
        channel_id: &str,
        owner_token: Option<&str>,
        guest_only: bool,
    ) -> Result<Subscription, StoreError> {
        let now = Instant::now();
        if guest_only {
            return match self.channels.entry(channel_id.to_string()) {
                Entry::Vacant(_) => Err(StoreError::NotFound("guest channel not found")),
                Entry::Occupied(mut occ) => {
                    if occ.get().is_expired(now) {
                        let was_guest = occ.get().guest.is_some();
                        if was_guest {
                            let removed = occ.remove();
                            self.adjust_total_bytes(removed.stored_bytes(), 0);
                        }
                        return Err(StoreError::NotFound("guest channel expired"));
                    }
                    let slot = occ.get_mut();
                    let Some(ref g) = slot.guest else {
                        return Err(StoreError::NotFound("guest channel not found"));
                    };
                    if !owner_token.is_some_and(|t| ct_eq(&g.owner_hash, &hash_token(t))) {
                        return Err(StoreError::Forbidden("invalid owner token"));
                    }
                    slot.last_accessed = now;
                    let cached = slot.latest.clone();
                    let rx = slot.tx.subscribe();
                    Ok((cached, rx))
                }
            };
        }

        self.ensure_capacity(channel_id, 0);

        match self.channels.entry(channel_id.to_string()) {
            Entry::Vacant(vac) => {
                let mut slot = ChannelSlot::new(now + self.config.default_ttl, None);
                slot.last_accessed = now;
                let rx = slot.tx.subscribe();
                vac.insert(slot);
                Ok((None, rx))
            }
            Entry::Occupied(mut occ) => {
                if occ.get().is_expired(now) {
                    if occ.get().guest.is_some() {
                        let removed = occ.remove();
                        self.adjust_total_bytes(removed.stored_bytes(), 0);
                        return Err(StoreError::NotFound("guest channel expired"));
                    }
                    let slot = occ.get_mut();
                    let before = slot.stored_bytes();
                    slot.latest = None;
                    slot.history.clear();
                    slot.expires_at = now + self.config.default_ttl;
                    self.adjust_total_bytes(before, 0);
                }

                let slot = occ.get_mut();
                if let Some(ref g) = slot.guest {
                    if !owner_token.is_some_and(|t| ct_eq(&g.owner_hash, &hash_token(t))) {
                        return Err(StoreError::Forbidden("invalid owner token"));
                    }
                }
                slot.last_accessed = now;
                let cached = slot.latest.clone();
                let rx = slot.tx.subscribe();
                Ok((cached, rx))
            }
        }
    }

    pub fn sweep_expired(&self) {
        let now = Instant::now();
        let mut freed: usize = 0;
        self.channels.retain(|_, slot| {
            let expired = slot.is_expired(now);
            if expired && slot.guest.is_some() {
                freed = freed.saturating_add(slot.stored_bytes());
                return false;
            }
            // Keep non-guest slot if it still has active WS subscribers; just clear stale payload.
            if expired {
                let bytes = slot.stored_bytes();
                if slot.tx.receiver_count() > 0 {
                    slot.latest = None;
                    slot.history.clear();
                    freed = freed.saturating_add(bytes);
                    return true;
                }
                freed = freed.saturating_add(bytes);
                return false;
            }
            freed = freed.saturating_add(slot.prune_history(now));
            true
        });
        if freed > 0 {
            self.adjust_total_bytes(freed, 0);
        }
        self.rate_limiter.sweep();
    }
}
