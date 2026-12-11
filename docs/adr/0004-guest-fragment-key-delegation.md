---
status: accepted
---

# Ephemeral Guest Channels via URL Fragment Keys

Temporary guest sharing generates an isolated `(guest_channel, guest_key)` pair with a server-enforced permission (`write-only` or `read-once`) and short TTL, and encodes `guest_key` in the URL `#fragment` of the QR code. Because browsers never transmit `#fragment` to the server, the relay stays blind while the guest browser encrypts/decrypts locally without installing an app or learning the owner's `Master Secret`.

## Considered Options

- **Sharing the owner's main channel with a temporary password**: Risks exposing the owner's ongoing personal clipboard stream and requires rotating the main `Master Secret` afterward.
- **Passing the guest key as a query parameter**: Leaks the encryption key into relay HTTP access logs and proxy traces.

## Consequences

- The relay must support lightweight ephemeral channel registration with permission checks and automatic TTL / read-once teardown.
- The embedded static web page must never send fragment parameters in any network request or analytics call.
