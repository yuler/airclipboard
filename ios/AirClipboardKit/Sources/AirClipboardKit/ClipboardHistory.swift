import Foundation

// Model types (`ClipboardHistorySource`, `ClipboardHistoryItem`) live in `ClipboardHistoryItem.swift`.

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

    public init(
        suite: String? = AppGroup.id,
        mediaDirectory: URL? = nil,
        maxMediaCacheBytes: Int64 = ClipboardMediaStore.defaultMaxTotalBytes
    ) {
        self.suite = suite
        self.mediaStore = ClipboardMediaStore(
            suite: suite,
            directory: mediaDirectory,
            maxTotalBytes: maxMediaCacheBytes
        )
    }

    public func mediaURL(for item: ClipboardHistoryItem) -> URL? {
        guard let name = item.mediaFileName, mediaStore.exists(name) else { return nil }
        return mediaStore.url(for: name)
    }

    public func shareableMediaURL(for item: ClipboardHistoryItem) -> URL? {
        guard let name = item.mediaFileName, mediaStore.exists(name) else { return nil }
        return mediaStore.shareableURL(for: name, originalFilename: item.filename)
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

    /// Whether the last paste test read nonempty text. This does not guarantee future access.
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
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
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
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal,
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

    // Large LAN-only blob helpers (`recordLargeFile`, `attachDownloadedMedia`, `reconcileMissingMedia`) live in `ClipboardHistory+Blob.swift`.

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
            guard EndpointValidation.isValidMessageID(env.id) else { continue }
            switch payload.op {
            case "clear":
                if payload.ts > maxClearTS { maxClearTS = payload.ts }
            case "delete":
                if let target = payload.targetID, EndpointValidation.isValidMessageID(target) {
                    deletedIDs.insert(target)
                }
            default:
                if let batchID = payload.batchID, !batchID.isEmpty, !EndpointValidation.isValidBlobID(batchID) {
                    continue
                }
                let kind = payload.effectiveKind
                if kind == .image || kind == .file {
                    if payload.isLANBlob {
                        if let blobID = payload.blobID, EndpointValidation.isValidBlobID(blobID) {
                            puts.append((env, payload))
                        }
                    } else if payload.decodedMediaData() != nil {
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
                let existing = items.first { $0.remoteID == env.id }
                let entryID = existing?.id ?? UUID()

                if payload.isLANBlob {
                    let preservedMedia = existing?.mediaFileName.flatMap { mediaStore.exists($0) ? $0 : nil }
                    let safeThumb = EndpointValidation.sanitizedThumbnailBase64(payload.thumbnail)
                    let safeDirectURLs = payload.directURLs?.filter { raw in
                        guard let u = URL(string: raw) else { return false }
                        return EndpointValidation.isAllowedDirectEndpointURL(u)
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
                            mediaFileName: preservedMedia,
                            byteSize: payload.byteSize ?? existing?.byteSize,
                            width: payload.width ?? existing?.width,
                            height: payload.height ?? existing?.height,
                            duration: payload.duration ?? existing?.duration,
                            thumbnailBase64: safeThumb ?? existing?.thumbnailBase64,
                            blobID: payload.blobID,
                            lanOnly: true,
                            directURLs: safeDirectURLs ?? existing?.directURLs,
                            batchID: payload.batchID ?? existing?.batchID,
                            batchIndex: payload.batchIndex ?? existing?.batchIndex,
                            batchTotal: payload.batchTotal ?? existing?.batchTotal,
                            source: source,
                            deviceName: sender.isEmpty ? nil : sender,
                            timestamp: ts,
                            isStarred: existing?.isStarred ?? false,
                            isArchived: existing?.isArchived ?? false
                        ),
                        at: 0
                    )
                } else if let mediaData = payload.decodedMediaData() {
                    let savedName: String
                    if let prevName = existing?.mediaFileName, mediaStore.exists(prevName) {
                        savedName = prevName
                    } else if let newlySaved = mediaStore.save(mediaData, mime: payload.mime, filename: payload.filename, id: entryID) {
                        savedName = newlySaved
                    } else {
                        continue
                    }
                    let safeThumb = EndpointValidation.sanitizedThumbnailBase64(payload.thumbnail)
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
                            duration: payload.duration,
                            thumbnailBase64: safeThumb,
                            batchID: payload.batchID ?? existing?.batchID,
                            batchIndex: payload.batchIndex ?? existing?.batchIndex,
                            batchTotal: payload.batchTotal ?? existing?.batchTotal,
                            source: source,
                            deviceName: sender.isEmpty ? nil : sender,
                            timestamp: ts,
                            isStarred: existing?.isStarred ?? false,
                            isArchived: existing?.isArchived ?? false
                        ),
                        at: 0
                    )
                }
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

    func trimAndCleanup(_ items: inout [ClipboardHistoryItem]) {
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

    func save(_ items: [ClipboardHistoryItem], groupID: String?) {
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
