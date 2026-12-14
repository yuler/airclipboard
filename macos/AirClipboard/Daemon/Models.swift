import Foundation

/// Socket API version this shell speaks (spec/PROTOCOL.md §6).
let supportedAPIVersion = 2

struct PeerInfo: Codable, Equatable, Identifiable, Sendable {
    var senderId: String
    var name: String
    var route: String
    var lastSeenUnix: Int64

    var id: String { senderId }

    enum CodingKeys: String, CodingKey {
        case senderId = "sender_id"
        case name, route
        case lastSeenUnix = "last_seen_unix"
    }
}

struct GroupSummary: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var name: String
    var channelPrefix: String?
    var relayUrl: String?
    var active: Bool

    enum CodingKeys: String, CodingKey {
        case id, name, active
        case channelPrefix = "channel_prefix"
        case relayUrl = "relay_url"
    }
}

struct DaemonStatus: Codable, Equatable {
    var apiVersion: Int
    var daemonVersion: String
    var paired: Bool
    var connected: Bool
    var paused: Bool
    var route: String
    var relayUrl: String?
    var relayTokenSet: Bool?
    var listenAddr: String?
    var directAddr: String?
    var directReady: Bool?
    var directError: String?
    var lanIp: String?
    var deviceName: String
    var groupName: String?
    var activeGroupId: String?
    var groups: [GroupSummary]?
    var autoBroadcast: Bool?
    var autoWriteClipboard: Bool?
    var lastSyncUnix: Int64?
    var lastSyncSender: String?
    var peers: [PeerInfo]?

    var isDirectReady: Bool { directReady ?? (!(directAddr ?? "").isEmpty && (directError ?? "").isEmpty) }
    var hasDirectError: Bool { !(directError ?? "").isEmpty }
    var connectedPeers: [PeerInfo] { peers ?? [] }
    var allGroups: [GroupSummary] { groups ?? [] }
    var activeGroupName: String {
        if let n = groupName, !n.isEmpty { return n }
        return allGroups.first(where: { $0.active })?.name ?? String(localized: "Personal")
    }
    var isAutoBroadcastEnabled: Bool { autoBroadcast ?? false }
    var isAutoWriteClipboardEnabled: Bool { autoWriteClipboard ?? true }

    enum CodingKeys: String, CodingKey {
        case apiVersion = "api_version", daemonVersion = "daemon_version"
        case paired, connected, paused, route
        case relayUrl = "relay_url", relayTokenSet = "relay_token_set"
        case listenAddr = "listen_addr", directAddr = "direct_addr"
        case directReady = "direct_ready", directError = "direct_error"
        case lanIp = "lan_ip"
        case deviceName = "device_name", lastSyncUnix = "last_sync_unix", lastSyncSender = "last_sync_sender"
        case groupName = "group_name", activeGroupId = "active_group_id", groups
        case autoBroadcast = "auto_broadcast", autoWriteClipboard = "auto_write_clipboard"
        case peers
    }
}

struct RecentPayload: Codable, Equatable, Identifiable {
    var id: String
    var text: String
    var sender: String
    var direction: String
    var route: String
    var ts: Int64
}

struct DaemonEvent: Codable, Equatable {
    var type: String
    var sender: String?
    var route: String?
    var reason: String?
    var size: Int?
    var ts: Int64?
}

struct PairingURIResponse: Codable, Equatable {
    var pairingURI: String

    enum CodingKeys: String, CodingKey {
        case pairingURI = "pairing_uri"
    }
}

enum GuestMode: String, Codable, CaseIterable, Equatable, Sendable {
    case writeOnly = "write-only"
    case readOnce = "read-once"
}

struct GuestSession: Codable, Equatable, Identifiable, Sendable {
    var channelId: String
    var mode: GuestMode
    var guestUrl: String
    var expiresAt: Int64

    var id: String { channelId }

    enum CodingKeys: String, CodingKey {
        case channelId = "channel_id"
        case mode
        case guestUrl = "guest_url"
        case expiresAt = "expires_at"
    }
}

struct SkipWarning: Equatable {
    var reason: String
    var size: Int?
    var ts: Int64

    static func from(_ event: DaemonEvent) -> SkipWarning? {
        guard event.type == "payload_skipped" else { return nil }
        return SkipWarning(
            reason: event.reason ?? "unknown",
            size: event.size,
            ts: event.ts ?? Int64(Date().timeIntervalSince1970)
        )
    }
}

enum DaemonError: Error, Equatable {
    case unreachable
    case http(Int)
    case serverError(Int, String)
    case malformed
}

func defaultSocketPath(env: [String: String] = ProcessInfo.processInfo.environment) -> String {
    if let p = env["AIRCLIPBOARD_SOCKET"], !p.isEmpty { return p }
    let state = env["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : $0 }
        ?? (NSHomeDirectory() as NSString).appendingPathComponent(".local/state")
    return (state as NSString).appendingPathComponent("airclipboard/daemon.sock")
}
