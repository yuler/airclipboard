import Foundation

/// Socket API version this shell speaks (spec/PROTOCOL.md §6).
let supportedAPIVersion = 3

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

struct RecentPayload: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var kind: String?
    var text: String
    var mime: String?
    var filename: String?
    var byteSize: Int?
    var width: Int?
    var height: Int?
    var duration: Double?
    var thumbnail: String?
    var blobId: String?
    var lanOnly: Bool?
    var directUrls: [String]?
    var batchId: String?
    var batchIndex: Int?
    var batchTotal: Int?
    var savedPath: String?
    var sender: String
    var direction: String
    var route: String
    var queued: Bool?
    var ts: Int64

    var effectiveKind: String {
        guard let kind, !kind.isEmpty else { return "text" }
        return kind
    }

    var effectiveText: String { text }
    var isImage: Bool { effectiveKind == "image" }
    var isFile: Bool { effectiveKind == "file" }

    enum CodingKeys: String, CodingKey {
        case id, kind, text, mime, filename, width, height, duration, thumbnail, sender, direction, route, queued, ts
        case byteSize = "byte_size"
        case blobId = "blob_id"
        case lanOnly = "lan_only"
        case directUrls = "direct_urls"
        case batchId = "batch_id"
        case batchIndex = "batch_index"
        case batchTotal = "batch_total"
        case savedPath = "saved_path"
    }

    init(
        id: String,
        kind: String? = nil,
        text: String = "",
        mime: String? = nil,
        filename: String? = nil,
        byteSize: Int? = nil,
        width: Int? = nil,
        height: Int? = nil,
        duration: Double? = nil,
        thumbnail: String? = nil,
        blobId: String? = nil,
        lanOnly: Bool? = nil,
        directUrls: [String]? = nil,
        batchId: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        savedPath: String? = nil,
        sender: String,
        direction: String,
        route: String,
        queued: Bool? = nil,
        ts: Int64
    ) {
        self.id = id
        self.kind = kind
        self.text = text
        self.mime = mime
        self.filename = filename
        self.byteSize = byteSize
        self.width = width
        self.height = height
        self.duration = duration
        self.thumbnail = thumbnail
        self.blobId = blobId
        self.lanOnly = lanOnly
        self.directUrls = directUrls
        self.batchId = batchId
        self.batchIndex = batchIndex
        self.batchTotal = batchTotal
        self.savedPath = savedPath
        self.sender = sender
        self.direction = direction
        self.route = route
        self.queued = queued
        self.ts = ts
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        mime = try c.decodeIfPresent(String.self, forKey: .mime)
        filename = try c.decodeIfPresent(String.self, forKey: .filename)
        byteSize = try c.decodeIfPresent(Int.self, forKey: .byteSize)
        width = try c.decodeIfPresent(Int.self, forKey: .width)
        height = try c.decodeIfPresent(Int.self, forKey: .height)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        thumbnail = try c.decodeIfPresent(String.self, forKey: .thumbnail)
        blobId = try c.decodeIfPresent(String.self, forKey: .blobId)
        lanOnly = try c.decodeIfPresent(Bool.self, forKey: .lanOnly)
        directUrls = try c.decodeIfPresent([String].self, forKey: .directUrls)
        batchId = try c.decodeIfPresent(String.self, forKey: .batchId)
        batchIndex = try c.decodeIfPresent(Int.self, forKey: .batchIndex)
        batchTotal = try c.decodeIfPresent(Int.self, forKey: .batchTotal)
        savedPath = try c.decodeIfPresent(String.self, forKey: .savedPath)
        sender = try c.decodeIfPresent(String.self, forKey: .sender) ?? ""
        direction = try c.decodeIfPresent(String.self, forKey: .direction) ?? ""
        route = try c.decodeIfPresent(String.self, forKey: .route) ?? ""
        queued = try c.decodeIfPresent(Bool.self, forKey: .queued)
        ts = try c.decodeIfPresent(Int64.self, forKey: .ts) ?? 0
    }
}

struct PushResponse: Codable, Equatable, Sendable {
    var route: String?
    var deliveredCount: Int?
    var queued: Bool?

    enum CodingKeys: String, CodingKey {
        case route, queued
        case deliveredCount = "delivered_count"
    }

    init(route: String? = nil, deliveredCount: Int? = nil, queued: Bool? = nil) {
        self.route = route
        self.deliveredCount = deliveredCount
        self.queued = queued
    }
}

struct DownloadRecentResponse: Codable, Equatable, Sendable {
    var savedPath: String

    enum CodingKeys: String, CodingKey {
        case savedPath = "saved_path"
    }
}

struct BatchSkippedItem: Codable, Equatable, Sendable {
    var path: String
    var reason: String
}

struct BatchSentItem: Codable, Equatable, Sendable {
    var path: String
    var filename: String
    var route: String
    var lanOnly: Bool?
    var batchIndex: Int

    enum CodingKeys: String, CodingKey {
        case path, filename, route
        case lanOnly = "lan_only"
        case batchIndex = "batch_index"
    }
}

struct BatchPushResponse: Codable, Equatable, Sendable {
    var batchId: String
    var total: Int
    var sent: [BatchSentItem]
    var skipped: [BatchSkippedItem]?
    var deliveredCount: Int?
    var queued: Bool?

    enum CodingKeys: String, CodingKey {
        case total, sent, skipped, queued
        case batchId = "batch_id"
        case deliveredCount = "delivered_count"
    }
}

struct BatchSaveResponse: Codable, Equatable, Sendable {
    var batchId: String
    var savedDir: String
    var savedPaths: [String]
    var failed: [BatchSkippedItem]?

    enum CodingKeys: String, CodingKey {
        case failed
        case batchId = "batch_id"
        case savedDir = "saved_dir"
        case savedPaths = "saved_paths"
    }
}

struct DaemonEvent: Codable, Equatable {
    var type: String
    var sender: String?
    var route: String?
    var reason: String?
    var size: Int?
    var batchId: String?
    var batchIndex: Int?
    var batchTotal: Int?
    var ts: Int64?

    enum CodingKeys: String, CodingKey {
        case type, sender, route, reason, size, ts
        case batchId = "batch_id"
        case batchIndex = "batch_index"
        case batchTotal = "batch_total"
    }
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
