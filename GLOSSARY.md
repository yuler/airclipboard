# airclipboard

Personal cross-device plain-text clipboard sync built around zero-account pairing, end-to-end encryption, three-tier routing, and a blind relay.

## Language

**Master Secret**:
The root pairing secret shared only among a user's paired devices, from which channel identity and encryption keys are derived.
_Avoid_: Password, token, account key

**Channel**:
The logical sync stream shared by paired devices, identified to the relay only by an opaque derived identifier.
_Avoid_: Room, topic, inbox, account

**Blind Relay**:
A stateless-auth forwarding service that routes encrypted clipboard payloads and briefly holds only the latest ciphertext per channel without ever seeing plaintext or keys.
_Avoid_: Sync server, cloud database, backend

**Direct Endpoint**:
A desktop device's own reachable address on a local network or Tailscale mesh, preferred over the blind relay when reachable.
_Avoid_: Local server, peer URL

**Guest Channel**:
An isolated, short-lived channel scoped to a single temporary sharing session with restricted permissions (write-only or read-once) so guests never access the owner's main channel or Master Secret.
_Avoid_: Temp room, shared link, public channel, guest session

**Guest Owner**:
The single device that created a Guest Channel and the only party allowed to Close it.
_Avoid_: Host, creator, admin

**Expire**:
The end of a Guest Channel when its TTL elapses.
_Avoid_: Timeout, lapse

**Burn**:
The end of a read-once Guest Channel when its Clipboard Payload is read for the first time.
_Avoid_: Consume, self-destruct

**Close**:
The Guest Owner ending a Guest Channel before it would Expire or Burn.
_Avoid_: Revoke, delete, cancel, stop sharing

**Clipboard Payload**:
A single short plain-text clipboard entry encrypted for transit between devices.
_Avoid_: Clip, message, file, history item

**Headless Daemon**:
The background sync process on desktop platforms that owns transport, encryption, and system clipboard integration independently of any UI shell.
_Avoid_: Agent, worker, background app

**Pairing URI**:
The `airclipboard://pair` URI encoded in a pairing QR code carrying the Master Secret, Relay URL, and optional Direct Endpoint hints.
_Avoid_: Invite link, join URL, config string

**UI Shell**:
A thin native desktop front end (such as the macOS menu bar app) that displays and controls the Headless Daemon without owning any sync, encryption, or pairing logic.
_Avoid_: Client, frontend, GUI app

**Recent Payloads**:
The last few decrypted Clipboard Payloads held only in the Headless Daemon's memory, lost on restart and never persisted.
_Avoid_: History, clipboard history, log

**Push**:
A device sending one Clipboard Payload to its Channel.
_Avoid_: Send, upload, share

**Pull**:
A device fetching the newest available Clipboard Payload from its Channel and writing it to its own clipboard, without removing it from the Channel.
_Avoid_: Fetch, download, sync, receive

**Re-key**:
Replacing a Channel's Master Secret so that every device not paired again with the new secret is cut off.
_Avoid_: Reset, revoke, unpair, rotate

**Leave**:
A device deleting its own copy of the Master Secret and exiting the Channel, leaving every other device unaffected.
_Avoid_: Unpair, disconnect, logout

**Paused**:
A daemon state in which local clipboard changes are no longer sent automatically, while incoming Clipboard Payloads and manual push or pull still work.
_Avoid_: Offline, disabled, muted
