---
status: accepted
---

# Asymmetric Transport and Three-Tier Routing

Desktop clients maintain a persistent WebSocket (`WSS`) to the relay and listen on a local HTTP port, while mobile clients never hold background WebSockets and only send stateless HTTP/HTTPS `POST`/`GET` requests. Senders probe endpoints in order—LAN direct (plain HTTP with mDNS `_airclipboard._tcp` discovery, 150ms timeout), Tailscale direct (plain HTTP over WireGuard), then Relay (HTTPS)—relying on AES-256-GCM E2EE + AAD for confidentiality and integrity on direct hops. In multi-desktop setups, senders push to reachable direct endpoints in parallel and ensure the relay also receives the ciphertext (deduplicated by message `id`) so sleeping or off-LAN desktops catch up. The relay caches only the single latest ciphertext per channel in memory with a short TTL (5–10 minutes) rather than persisting history.

## Considered Options

- **Persistent WebSocket on mobile**: Drains battery and gets killed aggressively by iOS/Android background restrictions, making short-lived triggers (Shortcuts, Quick Settings tiles) unreliable.
- **Self-signed HTTPS on LAN direct endpoints**: Requires distributing and pinning self-signed certificates across iOS ATS and Android Network Security Config for zero confidentiality gain over E2EE payloads.
- **Relay-only routing with persistent clipboard history**: Simpler routing logic, but adds unnecessary WAN latency on local networks and turns a lightweight relay into a stateful database with privacy liability.

## Consequences

- Mobile push/pull flows must complete within ~1 second and tolerate sleeping desktops via the relay's short-TTL memory slot.
- Desktop clients must expose the same minimal HTTP push endpoint locally as the relay, and include `id` + `sender_id` in the envelope for cross-tier deduplication and echo prevention.
