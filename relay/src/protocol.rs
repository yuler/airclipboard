use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
pub struct WireEnvelope {
    pub v: u8,
    pub id: String,
    pub sender_id: String,
    pub nonce: String,
    pub ciphertext: String,
}

impl WireEnvelope {
    pub fn validate(&self) -> Result<(), &'static str> {
        if self.v != 1 {
            return Err("unsupported protocol version");
        }
        if self.id.is_empty() || self.id.len() > 64 || !self.id.is_ascii() {
            return Err("invalid envelope id");
        }
        if self.sender_id.is_empty() || self.sender_id.len() > 64 || !self.sender_id.is_ascii() {
            return Err("invalid sender_id");
        }
        if self.nonce.is_empty() || self.nonce.len() > 64 {
            return Err("invalid nonce");
        }
        if self.ciphertext.is_empty() {
            return Err("empty ciphertext");
        }
        Ok(())
    }
}

pub fn is_valid_channel_id(id: &str) -> bool {
    let len = id.len();
    (16..=64).contains(&len)
        && id
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_')
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "kebab-case")]
pub enum GuestMode {
    WriteOnly,
    ReadOnce,
}

#[derive(Debug, Deserialize)]
pub struct GuestCreateRequest {
    pub channel_id: String,
    pub mode: GuestMode,
    pub ttl_seconds: Option<u64>,
    pub envelope: Option<WireEnvelope>,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct GuestCreateResponse {
    pub ok: bool,
    pub channel_id: String,
    pub mode: GuestMode,
    pub expires_at: u64,
    pub owner_token: String,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct PushResponse {
    pub ok: bool,
    pub id: String,
    pub subscribers: usize,
}

#[derive(Debug, Serialize, Deserialize)]
pub struct ErrorResponse {
    pub error: String,
}
