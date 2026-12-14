import Foundation

/// Where a clipboard history entry originated.
public enum ClipboardHistorySource: String, Codable, Equatable, Sendable {
    case clipboard
    case pushed
    case pulled
    case shared
}

/// A single plain-text entry stored in the shared iOS group clipboard history.
public struct ClipboardHistoryItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var remoteID: String?
    public var text: String
    public var source: ClipboardHistorySource
    public var deviceName: String?
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        remoteID: String? = nil,
        text: String,
        source: ClipboardHistorySource,
        deviceName: String? = nil,
        timestamp: Date = .now
    ) {
        self.id = id
        self.remoteID = remoteID
        self.text = text
        self.source = source
        self.deviceName = deviceName
        self.timestamp = timestamp
    }
}

/// Persists recent plain-text clipboard items in the shared App Group UserDefaults so the
/// host app, Share Extension, Shortcuts, and Control Center share one history per group.
public struct ClipboardHistoryStore: Sendable {
    public static let maxItems = 50
    public static let maxTextBytes = ClipClient.maxTextBytes

    private let itemsKeyPrefix = "clipboardHistoryItems"
    private let autoCaptureKey = "clipboardHistoryAutoCapture"
    private let suite: String?

    public init(suite: String? = AppGroup.id) {
        self.suite = suite
    }

    private var defaults: UserDefaults {
        suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    private func storageKey(for groupID: String?) -> String {
        guard let groupID, !groupID.isEmpty else { return itemsKeyPrefix }
        return "\(itemsKeyPrefix).\(groupID)"
    }

    /// Legacy setting retained for compatibility; defaults to false under shared group history mode.
    public var autoCaptureClipboard: Bool {
        get {
            guard defaults.object(forKey: autoCaptureKey) != nil else { return false }
            return defaults.bool(forKey: autoCaptureKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: autoCaptureKey)
        }
    }

    /// Returns stored history items ordered newest first.
    public func load(groupID: String? = nil) -> [ClipboardHistoryItem] {
        guard let data = defaults.data(forKey: storageKey(for: groupID)),
              let items = try? JSONDecoder().decode([ClipboardHistoryItem].self, from: data)
        else { return [] }
        return items
    }

    /// Records `text` at the top of history, deduplicating exact matches and enforcing size/count limits.
    /// Ignores empty, whitespace-only, or >64 KB text.
    @discardableResult
    public func record(
        text: String,
        source: ClipboardHistorySource,
        deviceName: String? = nil,
        timestamp: Date = .now,
        remoteID: String? = nil,
        groupID: String? = nil
    ) -> [ClipboardHistoryItem] {
        var items = load(groupID: groupID)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return items }
        guard text.utf8.count <= Self.maxTextBytes else { return items }

        let cleanedDevice = deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDevice = (cleanedDevice?.isEmpty == false) ? cleanedDevice : nil

        items.removeAll { $0.text == text || (remoteID != nil && $0.remoteID == remoteID) }
        let entry = ClipboardHistoryItem(
            remoteID: remoteID,
            text: text,
            source: source,
            deviceName: normalizedDevice,
            timestamp: timestamp
        )
        items.insert(entry, at: 0)
        if items.count > Self.maxItems {
            items = Array(items.prefix(Self.maxItems))
        }
        save(items, groupID: groupID)
        return items
    }

    /// Merges decrypted group envelopes (newest-first from Relay/Direct) applying delete/clear tombstones.
    @discardableResult
    public func mergeRemoteEnvelopes(
        _ entries: [(WireEnvelope, ClipboardPayload)],
        groupID: String?,
        localSenderID: String
    ) -> [ClipboardHistoryItem] {
        var items = load(groupID: groupID)
        var maxClearTS: Int64 = 0
        var deletedIDs = Set<String>()
        var puts: [(WireEnvelope, ClipboardPayload)] = []

        for (env, payload) in entries {
            switch payload.op {
            case "clear":
                if payload.ts > maxClearTS { maxClearTS = payload.ts }
            case "delete":
                if let target = payload.targetID, !target.isEmpty { deletedIDs.insert(target) }
            default:
                if !payload.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                   payload.text.utf8.count <= Self.maxTextBytes {
                    puts.append((env, payload))
                }
            }
        }

        if maxClearTS > 0 {
            items.removeAll { Int64($0.timestamp.timeIntervalSince1970) <= maxClearTS }
        }
        if !deletedIDs.isEmpty {
            items.removeAll { item in
                guard let rid = item.remoteID else { return false }
                return deletedIDs.contains(rid)
            }
        }

        // Apply oldest-first so newest ends up at index 0.
        for (env, payload) in puts.reversed() {
            if deletedIDs.contains(env.id) { continue }
            if maxClearTS > 0 && payload.ts <= maxClearTS { continue }
            let source: ClipboardHistorySource = (env.senderID == localSenderID) ? .pushed : .pulled
            let sender = payload.sender.trimmingCharacters(in: .whitespacesAndNewlines)
            let ts = payload.ts > 0 ? Date(timeIntervalSince1970: TimeInterval(payload.ts)) : Date()
            items.removeAll { $0.text == payload.text || $0.remoteID == env.id }
            items.insert(
                ClipboardHistoryItem(
                    remoteID: env.id,
                    text: payload.text,
                    source: source,
                    deviceName: sender.isEmpty ? nil : sender,
                    timestamp: ts
                ),
                at: 0
            )
        }

        items.sort { $0.timestamp > $1.timestamp }
        if items.count > Self.maxItems {
            items = Array(items.prefix(Self.maxItems))
        }
        save(items, groupID: groupID)
        return items
    }

    @discardableResult
    public func remove(id: UUID, groupID: String? = nil) -> [ClipboardHistoryItem] {
        var items = load(groupID: groupID)
        items.removeAll { $0.id == id }
        save(items, groupID: groupID)
        return items
    }

    public func clear(groupID: String? = nil) {
        defaults.removeObject(forKey: storageKey(for: groupID))
    }

    private func save(_ items: [ClipboardHistoryItem], groupID: String?) {
        let key = storageKey(for: groupID)
        if items.isEmpty {
            defaults.removeObject(forKey: key)
            return
        }
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
    }
}
