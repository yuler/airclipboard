import Foundation

/// Where a clipboard history entry originated.
public enum ClipboardHistorySource: String, Codable, Equatable, Sendable {
    case clipboard
    case pushed
    case pulled
    case shared
}

/// A single text, image, or file entry stored in the shared iOS group clipboard history.
public struct ClipboardHistoryItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var remoteID: String?
    public var kind: ClipboardPayloadKind
    public var text: String
    public var mime: String?
    public var filename: String?
    public var mediaFileName: String?
    public var byteSize: Int?
    public var width: Int?
    public var height: Int?
    public var source: ClipboardHistorySource
    public var deviceName: String?
    public var timestamp: Date
    public var isStarred: Bool
    public var isArchived: Bool

    public init(
        id: UUID = UUID(),
        remoteID: String? = nil,
        kind: ClipboardPayloadKind = .text,
        text: String,
        mime: String? = nil,
        filename: String? = nil,
        mediaFileName: String? = nil,
        byteSize: Int? = nil,
        width: Int? = nil,
        height: Int? = nil,
        source: ClipboardHistorySource,
        deviceName: String? = nil,
        timestamp: Date = .now,
        isStarred: Bool = false,
        isArchived: Bool = false
    ) {
        self.id = id
        self.remoteID = remoteID
        self.kind = kind
        self.text = text
        self.mime = mime
        self.filename = filename
        self.mediaFileName = mediaFileName
        self.byteSize = byteSize
        self.width = width
        self.height = height
        self.source = source
        self.deviceName = deviceName
        self.timestamp = timestamp
        self.isStarred = isStarred
        self.isArchived = isArchived
    }

    enum CodingKeys: String, CodingKey {
        case id, remoteID, kind, text, mime, filename, mediaFileName, byteSize, width, height
        case source, deviceName, timestamp, isStarred, isArchived
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        remoteID = try c.decodeIfPresent(String.self, forKey: .remoteID)
        kind = try c.decodeIfPresent(ClipboardPayloadKind.self, forKey: .kind) ?? .text
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        mime = try c.decodeIfPresent(String.self, forKey: .mime)
        filename = try c.decodeIfPresent(String.self, forKey: .filename)
        mediaFileName = try c.decodeIfPresent(String.self, forKey: .mediaFileName)
        byteSize = try c.decodeIfPresent(Int.self, forKey: .byteSize)
        width = try c.decodeIfPresent(Int.self, forKey: .width)
        height = try c.decodeIfPresent(Int.self, forKey: .height)
        source = try c.decode(ClipboardHistorySource.self, forKey: .source)
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName)
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        isStarred = try c.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
    }
}

/// Persists recent clipboard history metadata in the shared App Group UserDefaults and
/// binary media blobs in the App Group container's `Media/` directory.
public struct ClipboardHistoryStore: Sendable {
    public static let maxItems = 50
    public static let maxTextBytes = ClipClient.maxTextBytes
    public static let maxMediaBytes = ClipClient.maxMediaBytes

    private let itemsKeyPrefix = "clipboardHistoryItems"
    private let autoCaptureKey = "clipboardHistoryAutoCapture"
    private let liveSyncEnabledKey = "clipboardLiveSyncEnabled"
    private let autoCopyIncomingKey = "clipboardAutoCopyIncoming"
    private let pastePermissionVerifiedKey = "clipboardPastePermissionVerified"
    private let shortcutsCardDismissedKey = "clipboardShortcutsCardDismissed"
    private let suite: String?
    public let mediaStore: ClipboardMediaStore

    public init(suite: String? = AppGroup.id, mediaDirectory: URL? = nil) {
        self.suite = suite
        self.mediaStore = ClipboardMediaStore(suite: suite, directory: mediaDirectory)
    }

    public func mediaURL(for item: ClipboardHistoryItem) -> URL? {
        guard let name = item.mediaFileName else { return nil }
        return mediaStore.url(for: name)
    }

    public func mediaData(for item: ClipboardHistoryItem) -> Data? {
        guard let name = item.mediaFileName else { return nil }
        return mediaStore.load(name)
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

        let existing = items.first { ($0.kind == .text && $0.text == text) || (remoteID != nil && $0.remoteID == remoteID) }
        items.removeAll { ($0.kind == .text && $0.text == text) || (remoteID != nil && $0.remoteID == remoteID) }
        let entry = ClipboardHistoryItem(
            remoteID: remoteID,
            kind: .text,
            text: text,
            source: source,
            deviceName: normalizedDevice,
            timestamp: timestamp,
            isStarred: existing?.isStarred ?? false,
            isArchived: false
        )
        items.insert(entry, at: 0)
        trimAndCleanup(&items)
        save(items, groupID: groupID)
        return items
    }

    /// Records an image or file entry, saving its binary payload on disk in `mediaStore`.
    @discardableResult
    public func recordMedia(
        kind: ClipboardPayloadKind,
        data: Data,
        mime: String,
        filename: String?,
        width: Int? = nil,
        height: Int? = nil,
        source: ClipboardHistorySource,
        deviceName: String? = nil,
        timestamp: Date = .now,
        remoteID: String? = nil,
        groupID: String? = nil
    ) -> [ClipboardHistoryItem] {
        var items = load(groupID: groupID)
        guard kind == .image || kind == .file, !data.isEmpty, data.count <= Self.maxMediaBytes else { return items }

        let cleanedDevice = deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDevice = (cleanedDevice?.isEmpty == false) ? cleanedDevice : nil

        let existing = remoteID.flatMap { rid in items.first { $0.remoteID == rid } }
        let entryID = existing?.id ?? UUID()
        let savedName: String
        if let prevName = existing?.mediaFileName, mediaStore.url(for: prevName) != nil {
            savedName = prevName
        } else if let newlySaved = mediaStore.save(data, mime: mime, filename: filename, id: entryID) {
            savedName = newlySaved
        } else {
            return items
        }

        if let rid = remoteID {
            items.removeAll { $0.remoteID == rid }
        }
        let entry = ClipboardHistoryItem(
            id: entryID,
            remoteID: remoteID,
            kind: kind,
            text: "",
            mime: mime,
            filename: filename,
            mediaFileName: savedName,
            byteSize: data.count,
            width: width,
            height: height,
            source: source,
            deviceName: normalizedDevice,
            timestamp: timestamp,
            isStarred: existing?.isStarred ?? false,
            isArchived: false
        )
        items.insert(entry, at: 0)
        trimAndCleanup(&items)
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
                let kind = payload.effectiveKind
                if kind == .image || kind == .file {
                    if payload.decodedMediaData() != nil {
                        puts.append((env, payload))
                    }
                } else if !payload.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                          payload.text.utf8.count <= Self.maxTextBytes {
                    puts.append((env, payload))
                }
            }
        }

        if maxClearTS > 0 {
            let dropped = items.filter { Int64($0.timestamp.timeIntervalSince1970) <= maxClearTS }
            cleanupMedia(for: dropped)
            items.removeAll { Int64($0.timestamp.timeIntervalSince1970) <= maxClearTS }
        }
        if !deletedIDs.isEmpty {
            let dropped = items.filter { item in
                guard let rid = item.remoteID else { return false }
                return deletedIDs.contains(rid)
            }
            cleanupMedia(for: dropped)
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
            let kind = payload.effectiveKind

            if kind == .image || kind == .file {
                guard let mediaData = payload.decodedMediaData() else { continue }
                let existing = items.first { $0.remoteID == env.id }
                let entryID = existing?.id ?? UUID()
                let savedName: String
                if let prevName = existing?.mediaFileName, mediaStore.load(prevName) != nil {
                    savedName = prevName
                } else if let newlySaved = mediaStore.save(mediaData, mime: payload.mime, filename: payload.filename, id: entryID) {
                    savedName = newlySaved
                } else {
                    continue
                }
                items.removeAll { $0.remoteID == env.id }
                items.insert(
                    ClipboardHistoryItem(
                        id: entryID,
                        remoteID: env.id,
                        kind: kind,
                        text: "",
                        mime: payload.mime,
                        filename: payload.filename,
                        mediaFileName: savedName,
                        byteSize: mediaData.count,
                        width: payload.width,
                        height: payload.height,
                        source: source,
                        deviceName: sender.isEmpty ? nil : sender,
                        timestamp: ts,
                        isStarred: existing?.isStarred ?? false,
                        isArchived: existing?.isArchived ?? false
                    ),
                    at: 0
                )
            } else {
                let existing = items.first { ($0.kind == .text && $0.text == payload.text) || $0.remoteID == env.id }
                items.removeAll { ($0.kind == .text && $0.text == payload.text) || $0.remoteID == env.id }
                items.insert(
                    ClipboardHistoryItem(
                        id: existing?.id ?? UUID(),
                        remoteID: env.id,
                        kind: .text,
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
        }

        items.sort { $0.timestamp > $1.timestamp }
        trimAndCleanup(&items)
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
        cleanupMedia(for: items.filter { $0.id == id })
        items.removeAll { $0.id == id }
        save(items, groupID: groupID)
        return items
    }

    @discardableResult
    public func remove(ids: Set<UUID>, groupID: String? = nil) -> [ClipboardHistoryItem] {
        guard !ids.isEmpty else { return load(groupID: groupID) }
        var items = load(groupID: groupID)
        cleanupMedia(for: items.filter { ids.contains($0.id) })
        items.removeAll { ids.contains($0.id) }
        save(items, groupID: groupID)
        return items
    }

    public func clear(groupID: String? = nil) {
        let existing = load(groupID: groupID)
        cleanupMedia(for: existing)
        defaults.removeObject(forKey: storageKey(for: groupID))
    }

    private func trimAndCleanup(_ items: inout [ClipboardHistoryItem]) {
        guard items.count > Self.maxItems else { return }
        let evicted = Array(items.dropFirst(Self.maxItems))
        cleanupMedia(for: evicted)
        items = Array(items.prefix(Self.maxItems))
    }

    private func cleanupMedia(for items: [ClipboardHistoryItem]) {
        let names = items.compactMap(\.mediaFileName)
        if !names.isEmpty {
            mediaStore.deleteAll(mediaFileNames: names)
        }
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
