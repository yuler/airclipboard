---
status: accepted
---

# Relay-Issued Owner Token for Closing Guest Channels

To let the **Guest Owner** **Close** a **Guest Channel** before it would Expire or Burn, `POST /v1/guest` returns a random 32-byte `owner_token` exactly once. The relay keeps only its SHA-256 hash and checks it in constant time. `DELETE /v1/guest/{channel_id}` must carry the token in a dedicated `X-Airclipboard-Owner-Token` header, and the endpoint does not require `AIRCLIPBOARD_RELAY_TOKEN`. Possessing the `guest_channel` ID is not proof of ownership: the guest URL carries it, and guest channel operations already skip the optional relay token. Only the creating device can Close. The daemon holds the token in memory only, so after a daemon restart the channel can only Expire, which takes at most one hour.

## Considered Options

- **Reuse `AIRCLIPBOARD_RELAY_TOKEN`**: The relay token is optional and is shared by every client of the relay, so it does not identify the owner of a specific Guest Channel.
- **Client-generated secret, hash sent at creation**: The relay never holds a usable token, but the relay is in-memory only, so a memory compromise exposes everything regardless. Clients would carry more logic for little gain.
- **Proof derived from the Master Secret (HKDF over `guest_channel`)**: Survives daemon restarts and would let any paired device Close. It changes the crypto layer, which requires new cross-language test vectors, and multi-device Close was ruled out of scope.

## Consequences

- `owner_token` is named for ownership rather than deletion so that a later change can also require it for the owner's WebSocket subscription on a Guest Channel.
- The relay closes all WebSocket subscribers of a Guest Channel when it is Closed. Clients treat `404` from `DELETE` as success, because the channel may already have Expired or Burned.
