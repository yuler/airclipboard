---
status: accepted
---

# Blind Relay and Zero-Account E2EE

All clipboard sync uses zero-account pairing from a 256-bit local `Master Secret`, deriving a routing `channel_id` and a device-only `enc_key` via HKDF-SHA256, and encrypting payloads with AES-256-GCM (fresh 96-bit nonce, `channel_id` and protocol version in AAD). The relay never sees plaintext, keys, or user identities, which keeps self-hosting trivial and eliminates account/auth attack surface.

## Considered Options

- **Account-based sync with server-side auth (OAuth / API tokens)**: Adds user management, databases, and credential rotation overhead for a personal clipboard tool.
- **Transport-only encryption (TLS without E2EE)**: Simpler client code, but requires trusting any hosted relay (e.g., Cloudflare Workers) with sensitive clipboard contents like passwords or 2FA codes.

## Consequences

- Encryption is implemented independently in Go, Swift, Kotlin, and TypeScript, so `spec/crypto-test-vectors.json` is mandatory and must pass in every client's CI before merging any crypto change.
- Losing the `Master Secret` cannot be recovered by the relay; re-pairing requires scanning a new QR code.
