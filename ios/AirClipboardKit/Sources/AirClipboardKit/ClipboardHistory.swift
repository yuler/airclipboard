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
    public var isStarred: Bool
    public var isArchived: Bool

    public init(
        id: UUID = UUID(),
        remoteID: String? = nil,
        text: String,
        source: ClipboardHistorySource,
        deviceName: String? = nil,
        timestamp: Date = .now,
        isStarred: Bool = false,
        isArchived: Bool = false
    ) {
        self.id = id
        self.remoteID = remoteID
        self.text = text
        self.source = source
        self.deviceName = deviceName
        self.timestamp = timestamp
        self.isStarred = isStarred
        self.isArchived = isArchived
    }

    enum CodingKeys: String, CodingKey {
        case id, remoteID, text, source, deviceName, timestamp, isStarred, isArchived
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        remoteID = try c.decodeIfPresent(String.self, forKey: .remoteID)
        text = try c.decode(String.self, forKey: .text)
        source = try c.decode(ClipboardHistorySource.self, forKey: .source)
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName)
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        isStarred = try c.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
    }
}

/// Persists recent plain-text clipboard items in the shared App Group UserDefaults so the
/// host app, Share Extension, Shortcuts, and Control Center share one history per group.
public struct ClipboardHistoryStore: Sendable {
    public static let maxItems = 50
    public static let maxTextBytes = ClipClient.maxTextBytes

    private let itemsKeyPrefix = "clipboardHistoryItems"
    private let autoCaptureKey = "clipboardHistoryAutoCapture"
    private let liveSyncEnabledKey = "clipboardLiveSyncEnabled"
    private let autoCopyIncomingKey = "clipboardAutoCopyIncoming"
    private let pastePermissionVerifiedKey = "clipboardPastePermissionVerified"
    private let shortcutsCardDismissedKey = "clipboardShortcutsCardDismissed"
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

    /// Whether the app auto-reads the system pasteboard on foreground open. Defaults to false.
    public var autoCaptureClipboard: Bool {
        get {
            guard defaults.object(forKey: autoCaptureKey) != nil else { return false }
            return defaults.bool(forKey: autoCaptureKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: autoCaptureKey)
        }
    }

    /// Whether foreground live sync polling is active. Defaults to true.
    public var liveSyncEnabled: Bool {
        get {
            guard defaults.object(forKey: liveSyncEnabledKey) != nil else { return true }
            return defaults.bool(forKey: liveSyncEnabledKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: liveSyncEnabledKey)
        }
    }

    /// Whether newly received remote items are automatically written to the iPhone clipboard. Defaults to true.
    public var autoCopyIncoming: Bool {
        get {
            guard defaults.object(forKey: autoCopyIncomingKey) != nil else { return true }
            return defaults.bool(forKey: autoCopyIncomingKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: autoCopyIncomingKey)
        }
    }

    /// Whether the user has verified "Paste from Other Apps: Allow" via the in-app test. Defaults to false.
    public var pastePermissionVerified: Bool {
        get {
            guard defaults.object(forKey: pastePermissionVerifiedKey) != nil else { return false }
            return defaults.bool(forKey: pastePermissionVerifiedKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: pastePermissionVerifiedKey)
        }
    }

    /// Whether the compact Shortcuts Quick Triggers card on Home has been dismissed. Defaults to false.
    public var shortcutsCardDismissed: Bool {
        get {
            guard defaults.object(forKey: shortcutsCardDismissedKey) != nil else { return false }
            return defaults.bool(forKey: shortcutsCardDismissedKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: shortcutsCardDismissedKey)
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

        let existing = items.first { $0.text == text || (remoteID != nil && $0.remoteID == remoteID) }
        items.removeAll { $0.text == text || (remoteID != nil && $0.remoteID == remoteID) }
        let entry = ClipboardHistoryItem(
            remoteID: remoteID,
            text: text,
            source: source,
            deviceName: normalizedDevice,
            timestamp: timestamp,
            isStarred: existing?.isStarred ?? false,
            isArchived: false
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
            let existing = items.first { $0.text == payload.text || $0.remoteID == env.id }
            items.removeAll { $0.text == payload.text || $0.remoteID == env.id }
            items.insert(
                ClipboardHistoryItem(
                    id: existing?.id ?? UUID(),
                    remoteID: env.id,
                    text: payload.text,
                    source: source,
                    deviceName: sender.isEmpty ? nil : sender,
                    timestamp: ts,
                    isStarred: existing?.isStarred ?? false,
                    isArchived: existing?.isArchived ?? false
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
    public func toggleStar(id: UUID, groupID: String? = nil) -> [ClipboardHistoryItem] {
        var items = load(groupID: groupID)
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return items }
        items[idx].isStarred.toggle()
        save(items, groupID: groupID)
        return items
    }

    @discardableResult
    public func setStarred(ids: Set<UUID>, starred: Bool, groupID: String? = nil) -> [ClipboardHistoryItem] {
        guard !ids.isEmpty else { return load(groupID: groupID) }
        var items = load(groupID: groupID)
        for idx in items.indices where ids.contains(items[idx].id) {
            items[idx].isStarred = starred
        }
        save(items, groupID: groupID)
        return items
    }

    @discardableResult
    public func toggleArchive(id: UUID, groupID: String? = nil) -> [ClipboardHistoryItem] {
        var items = load(groupID: groupID)
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return items }
        items[idx].isArchived.toggle()
        save(items, groupID: groupID)
        return items
    }

    @discardableResult
    public func setArchived(ids: Set<UUID>, archived: Bool, groupID: String? = nil) -> [ClipboardHistoryItem] {
        guard !ids.isEmpty else { return load(groupID: groupID) }
        var items = load(groupID: groupID)
        for idx in items.indices where ids.contains(items[idx].id) {
            items[idx].isArchived = archived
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

    @discardableResult
    public func remove(ids: Set<UUID>, groupID: String? = nil) -> [ClipboardHistoryItem] {
        guard !ids.isEmpty else { return load(groupID: groupID) }
        var items = load(groupID: groupID)
        items.removeAll { ids.contains($0.id) }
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
