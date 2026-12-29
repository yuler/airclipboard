# airclipboard Wire Protocol Specification (v1)

This document defines the exact wire protocol, end-to-end encryption (E2EE) construction, URI formats, and local daemon interface shared by all `airclipboard` components (`relay/`, `cli/`, `macos/`, `ios/`, `android/`, `web/`, `cf-worker/`).

All terminology follows [`GLOSSARY.md`](../GLOSSARY.md).

---

## 1. Encoding & Limits

| Parameter                  | Value                                             |
| -------------------------- | ------------------------------------------------- |
| Binary encoding            | Base64url without padding (`RFC 4648 §5`)         |
| Plaintext text cap         | 65,536 bytes (64 KiB) UTF-8                       |
| Media decoded payload cap  | 4,194,304 bytes (4 MiB) for inline `image` / `file` |
| LAN direct blob cap        | 1,073,741,824 bytes (1 GiB) for `lan_only` `file` |
| Metadata thumbnail cap     | 32,768 bytes (32 KiB) decoded JPEG                  |
| Relay / Direct body cap    | 8,388,608 bytes (8 MiB) HTTP & WebSocket envelope   |
| Relay channel history cap  | 33,554,432 bytes (32 MiB) per channel             |
| Max items per batch push   | 20 items (`batch_total` ≤ 20)                     |
| Channel ID grammar         | `^[A-Za-z0-9_-]{16,64}$`                          |
| Default Relay slot TTL     | 300 seconds (5 minutes)                           |
| Guest Channel TTL bounds   | 30–3,600 seconds (default 600 seconds)            |
| Direct Endpoint probe cap  | 150 ms per LAN/Tailscale candidate                |

---

## 2. End-to-End Encryption (E2EE)

All implementations **must** pass every vector in [`spec/crypto-test-vectors.json`](./crypto-test-vectors.json).

### 2.1 Main Channel Key Derivation (HKDF-SHA256)

A paired device group shares a 32-byte (256-bit) random **Master Secret**. Keys are derived using `HKDF-SHA256` (`RFC 5869`) with an empty salt (`""`):

- `channel_id`: `base64url(HKDF-SHA256(ikm=master_secret, salt="", info="airclipboard-channel-v1", len=32))` (43 chars). Sent to the Blind Relay for routing.
- `enc_key`: `HKDF-SHA256(ikm=master_secret, salt="", info="airclipboard-aes256gcm-v1", len=32)` (raw 32 bytes). Never leaves local devices.

### 2.2 Guest Channel Keys

For temporary **Guest Channels**, the owner generates:

- `guest_channel`: 16 random bytes encoded as base64url without padding (22 chars).
- `guest_key`: 32 random bytes encoded as base64url without padding (43 chars).

Guest channels use the raw 32-byte `guest_key` directly as the AES-256-GCM key (no HKDF step).

### 2.3 Plaintext Payload

Before encryption, the clipboard entry is serialized as UTF-8 JSON:

```json
{
  "text": "Hello, airclipboard!",
  "sender": "iPhone 16",
  "ts": 1700000000
}
```

| Field      | Type    | Required | Description                                                                 |
| ---------- | ------- | -------- | --------------------------------------------------------------------------- |
| `text`     | string  | no*      | Plain-text clipboard content (≤ 64 KiB UTF-8); required when `kind` is text |
| `sender`   | string  | no       | Human-readable device name (defaults to `""`)                               |
| `ts`       | integer | yes      | Unix timestamp in seconds (UTC)                                             |
| `kind`     | string  | no       | `"text"` (default when omitted/empty), `"image"`, or `"file"`               |
| `mime`     | string  | no       | MIME type, e.g. `"image/png"`, `"image/jpeg"`, `"application/pdf"`          |
| `filename` | string  | no       | Original filename, e.g. `"Screenshot.png"`, `"report.pdf"`                  |
| `data`        | string   | no       | Standard base64 binary payload for inline `"image"` / `"file"` (≤ 4 MiB decoded)      |
| `byte_size`   | integer  | no       | Decoded byte size of media/file payload (required for `lan_only` blob metadata)       |
| `width`       | integer  | no       | Image or video pixel width                                                            |
| `height`      | integer  | no       | Image or video pixel height                                                           |
| `duration`    | number   | no       | Video or audio duration in seconds                                                    |
| `thumbnail`   | string   | no       | Standard base64 JPEG preview thumbnail (≤ 32 KiB decoded) for video/file cards        |
| `blob_id`     | string   | no       | Opaque blob ID (`^[A-Za-z0-9_-]{8,64}$`) served via LAN Direct `GET /blobs/{blob_id}` |
| `lan_only`    | boolean  | no       | `true` when binary data (4 MiB–1 GiB) is only fetched/pushed over LAN Direct HTTP     |
| `direct_urls` | string[] | no       | Optional Direct Endpoint base URLs where `blob_id` can be fetched                     |
| `batch_id`    | string   | no       | Shared opaque batch identifier (`^[A-Za-z0-9_-]{8,64}$`) grouping multi-item pushes   |
| `batch_index` | integer  | no       | 0-based position of this item within its batch (present when `batch_id` is set)       |
| `batch_total` | integer  | no       | Total valid items sent in the batch (1–20, computed after pre-flight filtering)       |

### 2.4 AES-256-GCM & Wire Envelope

- **Algorithm**: `AES-256-GCM` with 12-byte (96-bit) fresh random nonce and 16-byte authentication tag.
- **AAD**: UTF-8 bytes of `v1:<channel_id>` (where `<channel_id>` is either the derived main `channel_id` or `guest_channel`).
- **Ciphertext layout**: `ciphertext || tag` (tag appended to ciphertext), encoded as base64url without padding.

Wire Envelope JSON:

```json
{
  "v": 1,
  "id": "00000000-0000-4000-8000-000000000001",
  "sender_id": "device-iphone-16",
  "nonce": "<base64url-12-bytes>",
  "ciphertext": "<base64url-ciphertext-plus-tag>"
}
```

| Field        | Type    | Description                                                      |
| ------------ | ------- | ---------------------------------------------------------------- |
| `v`          | integer | Protocol version. Must be `1`.                                   |
| `id`         | string  | Unique message ID (1–64 ASCII chars) for cross-tier deduplication |
| `sender_id`  | string  | Per-device random ID (1–64 ASCII chars) for echo-loop prevention |
| `nonce`      | string  | Base64url (no padding) of 12-byte random nonce                   |
| `ciphertext` | string  | Base64url (no padding) of `ciphertext \|\| tag`                  |

---

## 3. URI Formats

### 3.1 Pairing URI

Encoded into pairing QR codes:

```text
airclipboard://pair?v=1&s=<master_secret_b64url>&r=<relay_url>[&d=<direct_url>][&t=<relay_token>]
```

| Param | Required | Description                                                  |
| ----- | -------- | ------------------------------------------------------------ |
| `v`   | yes      | Protocol version (`1`)                                       |
| `s`   | yes      | 32-byte Master Secret (base64url no-pad)                     |
| `r`   | yes      | Relay base URL (URL-encoded, e.g. `https://relay.example.com`) |
| `d`   | no       | Repeatable Direct Endpoint base URL (LAN / Tailscale)        |
| `t`   | no       | Optional `AIRCLIPBOARD_RELAY_TOKEN` for private relays            |

### 3.2 Guest Web URL

```text
https://<relay-host>/guest#c=<guest_channel>&k=<guest_key>&m=<w|r>
```

| Fragment Param | Values           | Description                                |
| -------------- | ---------------- | ------------------------------------------ |
| `c`            | `guest_channel`  | Ephemeral guest channel ID                 |
| `k`            | `guest_key`      | 32-byte AES-256 key (base64url no-pad)     |
| `m`            | `w` or `r`       | `w` = `write-only`, `r` = `read-once`      |

The `#fragment` is never transmitted to the server. Guest web code must never include `k` in any network request, query parameter, header, or log.

---

## 4. Blind Relay HTTP & WebSocket API

### 4.1 Authentication (Optional)

When `AIRCLIPBOARD_RELAY_TOKEN` is configured on the relay:

- HTTP requests to `/v1/channels/{channel_id}` (main channels) and `/v1/guest` must include `Authorization: Bearer <token>`.
- WebSocket upgrades to `/v1/channels/{channel_id}/ws` on main channels must include `Authorization: Bearer <token>` or query `?token=<token>`.
- Registered **Guest Channels** and static `/guest` assets do **not** require `AIRCLIPBOARD_RELAY_TOKEN` (the 128-bit random `guest_channel` acts as a short-lived capability for guest push/pull).
- WebSocket upgrades to `/v1/channels/{guest_channel}/ws` on an active **Guest Channel** require the `X-Airclipboard-Owner-Token` header instead of `AIRCLIPBOARD_RELAY_TOKEN` (header only; no query-parameter form), regardless of whether `AIRCLIPBOARD_RELAY_TOKEN` is configured.

### 4.2 Endpoints

| Method & Path                      | Description                                                                                                                                                                        |
| ---------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `GET /healthz`                     | Health check. Returns `200 OK` `{"status":"ok"}`.                                                                                                                                  |
| `POST /v1/channels/{channel_id}`   | Store latest Wire Envelope (≤ 8 MiB, TTL) and broadcast to WS subscribers. Returns `200 OK` `{"ok":true,"id":"..."}`.                                                              |
| `GET /v1/channels/{channel_id}`    | Return latest Wire Envelope (`200 OK`) or `204 No Content`. Optional `?burn=1` deletes slot on read.                                                                               |
| `GET /v1/channels/{channel_id}/ws` | Upgrade to WebSocket. Immediately sends cached envelope if present, then pushes new envelopes as text frames.                                                                      |
| `POST /v1/guest`                   | Register an ephemeral Guest Channel with `mode` (`write-only` / `read-once`), `ttl_seconds`, and optional initial `envelope`. Returns `201 Created` with a one-time `owner_token`. |
| `DELETE /v1/guest/{channel_id}`    | **Close** a Guest Channel. Requires header `X-Airclipboard-Owner-Token`; does not require `AIRCLIPBOARD_RELAY_TOKEN`. Returns `204 No Content`, `403 Forbidden`, or `404 Not Found`.         |
| `GET /guest`                       | Serve embedded static Guest Web UI.                                                                                                                                                |

### 4.3 Guest Channel Enforcement

- **`write-only`**:
  - `POST /v1/channels/{guest_channel}` stores and broadcasts to the owner's WS subscriber.
  - `GET /v1/channels/{guest_channel}` returns `403 Forbidden`.
- **`read-once`**:
  - Owner supplies initial `envelope` in `POST /v1/guest` (or pushes once before any read).
  - First `GET /v1/channels/{guest_channel}` returns `200 OK` with the envelope and immediately destroys the guest channel.
  - Subsequent `GET` returns `404 Not Found`; `POST` once populated returns `403 Forbidden`.
  - WebSocket upgrades without the `owner_token` are rejected (`403 Forbidden`) and do not Burn the slot, so only the Guest Owner can subscribe.
- **Owner token, WebSocket, and Close** (both modes; see ADR-0006):
  - `POST /v1/guest` generates a random 32-byte `owner_token` (base64url, no padding), returns it exactly once in the `201` body, and stores only its SHA-256 hash.
  - `GET /v1/channels/{guest_channel}/ws` on an active Guest Channel requires `X-Airclipboard-Owner-Token: <token>` (compared in constant time; no query-parameter form) and does not check `AIRCLIPBOARD_RELAY_TOKEN`. Missing or wrong token returns `403 Forbidden` without upgrading.
  - `DELETE /v1/guest/{channel_id}` with `X-Airclipboard-Owner-Token: <token>` compares the token in constant time. The standard rate limit applies.
    - `204 No Content`: the slot is removed and every WebSocket subscriber of the channel is closed.
    - `403 Forbidden`: wrong or missing token.
    - `404 Not Found`: unknown, Expired, or Burned channel.
  - There is no tombstone: a Closed channel is indistinguishable from a missing one. Clients treat `404` from `DELETE` as success.

---

## 5. Direct Endpoint HTTP API (LAN / Tailscale)

Desktop daemons listen on a local HTTP port and advertise `_airclipboard._tcp` via mDNS with TXT records `v=1` and `sender_id=<sender_id>`.

| Method & Path         | Description                                                                                                                                                     |
| --------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `GET /healthz`        | Returns `200 OK` `{"status":"ok","v":1,"sender_id":"..."}`.                                                                                                     |
| `POST /push`          | Accepts a Wire Envelope JSON (≤ 8 MiB), decrypts, deduplicates, writes system clipboard.                                                                        |
| `GET /latest`         | Returns the desktop's latest encrypted Wire Envelope (`200 OK`) or `204 No Content`.                                                                            |
| `GET /blobs/{blob_id}` | Streams an encrypted binary blob (`application/octet-stream`, ≤ 1 GiB decoded). Requires `X-Airclipboard-Channel`. Sets `X-Airclipboard-Plain-Size`.           |
| `POST /blobs/{blob_id}`| Accepts an encrypted binary blob stream (`application/octet-stream`, ≤ 1 GiB decoded) from a LAN peer (e.g. iOS). Requires `X-Airclipboard-Channel`.           |

### 5.1 Encrypted Binary Blob Framing (`ACBL` v1)

For `lan_only` files (4 MiB–1 GiB), binary payloads are streamed over Direct HTTP using chunked `AES-256-GCM` with the channel's derived `enc_key`:

1. **Header (8 bytes)**: ASCII `"ACBL"` (`0x41 0x43 0x42 0x4C`) + version `0x01` + 3 reserved zero bytes (`0x00 0x00 0x00`).
2. **Chunks** (repeated until EOF; default plaintext chunk size `1 MiB` = `1,048,576` bytes):
   - `chunk_index`: `uint32` big-endian (`0, 1, 2, ...`, strictly sequential)
   - `flags`: `uint8` (`0x00` = intermediate chunk, `0x01` = final chunk)
   - `nonce`: 12 random bytes per chunk
   - `cipher_len`: `uint32` big-endian (length of `ciphertext || tag`, `16 ≤ cipher_len ≤ 1,048,592`)
   - `ciphertext || tag`: `cipher_len` bytes encrypted with `AES-256-GCM(enc_key, nonce, plaintext, aad)`
3. **Chunk AAD**: UTF-8 bytes of `v1-blob:<channel_id>:<blob_id>:<chunk_index>:<flags>`.
4. **Validation**: Total decoded plaintext must be `1..1,073,741,824` bytes. The stream must end immediately after a chunk with `flags == 0x01`.

---

## 6. Headless Daemon Local Socket API (v2)

Desktop UI shells and CLI commands communicate with the running `airclipboard daemon` over a Unix Domain Socket (default `~/.local/state/airclipboard/daemon.sock`, overridable via `$XDG_STATE_HOME` or `AIRCLIPBOARD_SOCKET`) using HTTP/1.1 JSON + SSE.

### 6.1 Unpaired Mode & Pause Semantics

- **Unpaired mode**: `airclipboard daemon` starts even when no config file exists. The Unix socket is available immediately with sync loops (Direct Endpoint listener, Blind Relay WebSocket, clipboard watcher) idle and `paired: false`. Sync and pairing-export endpoints (`POST /push`, `POST /pull`, `POST /guest`, `GET /pairing-uri`, `POST /reset`) return `409 Conflict` until `POST /init` or `POST /pair` succeeds.
- **Pause semantics**: `POST /pause` pauses only the outgoing automatic clipboard watcher. Incoming sync (Direct Endpoint, Blind Relay, Guest Channel) and manual `POST /push` / `POST /pull` continue normally.

### 6.2 Endpoints

| Method & Path                | Description                                                                                                                                                                                                                                                                                                       |
| ---------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `GET /status`                | Returns `api_version` (`2`), `daemon_version`, `paired`, `connected`, `paused`, `route` (last successful route, or `relay_connected` before any sync), `channel_prefix`, `relay_url`, `direct_addr`, `device_name`, and last sync info.                                                                           |
| `POST /init`                 | Body `{"relay_url","relay_token","direct_endpoints","device_name","listen_addr"}` (all optional). Generates a new Master Secret, saves config (`0600`), starts/restarts sync loops, returns `Status`.                                                                                                             |
| `POST /pair`                 | Body `{"uri":"airclipboard://pair?...","device_name","listen_addr"}`. Parses Pairing URI, saves config (`0600`), starts/restarts sync loops, returns `Status`.                                                                                                                                                         |
| `GET /pairing-uri`           | Returns `{"pairing_uri":"airclipboard://pair?..."}` (`409 Conflict` if unpaired).                                                                                                                                                                                                                                      |
| `POST /reset`                | Generates a new Master Secret (preserving relay/device settings), clears in-memory state, saves config (`0600`), restarts sync loops, returns `Status` (`409 Conflict` if unpaired).                                                                                                                              |
| `POST /push`                          | Body `{"text":"..."}` (empty = read system clipboard) or media/file fields plus optional `batch_id`, `batch_index`, `batch_total`. Encrypts and routes (`409 Conflict` if unpaired).                                                                                                   |
| `POST /push-batch`                    | Body `{"paths":[...]}`. Pre-flights up to 20 files (filtering directories, `>1 GiB`, and `>4 MiB` when no LAN peer is reachable), assigns a `batch_id` and `batch_total`, pushes sequentially, and returns `batch_id`, `sent`, and `skipped`.                                          |
| `POST /pull`                          | Pulls latest payload (Direct → Relay), decrypts, writes clipboard, returns JSON (`409 Conflict` if unpaired).                                                                                                                                                                            |
| `POST /pause`                         | Pauses automatic outgoing clipboard watching. Incoming sync and manual push/pull continue.                                                                                                                                                                                               |
| `POST /resume`                        | Resumes automatic outgoing clipboard watching.                                                                                                                                                                                                                                             |
| `GET /recent`                         | Returns the last 50 decrypted payloads (sent and received, newest first) held in memory only (`[]` when empty; cleared on reset), including `batch_id`, `batch_index`, and `batch_total` when part of a batch.                                                                           |
| `POST /recent/{id}/write`             | Writes the specified recent payload to the local clipboard without triggering a re-push (`404 Not Found` if unknown).                                                                                                                                                                    |
| `POST /recent/batch/{batch_id}/save`  | Saves all items in `batch_id` (auto-downloading undownloaded `lan_only` blobs over LAN) into `dir` (defaults to `~/Downloads/AirClipboard-YYYYMMDD-HHMM/` when ≥2 items). Returns `saved_dir`, `saved_paths`, and `failed`.                                                                |
| `POST /recent/batch/{batch_id}/write` | Writes local/downloaded file URLs for all items in `batch_id` to the system clipboard (`fileURL` / `text/uri-list`) with the internal marker so no echo loop occurs.                                                                                                                     |
| `POST /guest`                | Body `{"mode":"write-only"\|"read-once","ttl_seconds":600,"text":"..."}`. Registers a Guest Channel and returns `guest_url`, `channel_id`, `mode`, `expires_at`. The relay `owner_token` stays in daemon memory only and is never returned; after a daemon restart the channel can only Expire.                   |
| `GET /guest`                 | Lists active (non-expired, non-cancelled) guest sessions with `channel_id`, `mode`, `guest_url`, and `expires_at`.                                                                                                                                                                                                |
| `DELETE /guest/{channel_id}` | **Close**: calls relay `DELETE /v1/guest/{channel_id}` with the in-memory `owner_token` (relay `404` counts as success), then cancels the local subscription and removes the session. Returns `502 Bad Gateway` and keeps the session if the relay call fails; `404 Not Found` if the daemon has no such session. |
| `GET /events`                | SSE (`text/event-stream`) stream of sync, status, and skip events.                                                                                                                                                                                                                                                |

### 6.3 SSE Event Types (`GET /events`)

| `type`               | Extra Fields                                                               | Description                                                |
| -------------------- | -------------------------------------------------------------------------- | ---------------------------------------------------------- |
| `status_changed`     | —                                                                          | Connection, pause, pairing, or guest session state changed |
| `clipboard_sent`     | `sender`, `route`                                                          | Local clipboard payload pushed                             |
| `clipboard_received` | `sender`, `route`                                                          | Remote clipboard payload received and written locally      |
| `guest_received`     | `sender`, `route` (`"guest"`)                                              | Payload received on an active `write-only` Guest Channel   |
| `payload_skipped`    | `reason` (`"concealed"` \|`"too_large"`), `size` (bytes, when `too_large`) | Outgoing clipboard entry skipped by watcher                |
