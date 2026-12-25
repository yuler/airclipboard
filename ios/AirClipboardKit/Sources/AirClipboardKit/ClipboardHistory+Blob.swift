import Foundation

// Large LAN-only blob history helpers (4–100 MiB) split from `ClipboardHistory.swift`.

extension ClipboardHistoryStore {
    /// Records a large LAN-only file entry (4–100 MiB), optionally importing the local file into `mediaStore`.
    @discardableResult
    public func recordLargeFile(
        fileURL: URL?,
        mime: String,
        filename: String,
        byteSize: Int,
        duration: Double? = nil,
        width: Int? = nil,
        height: Int? = nil,
        thumbnailBase64: String? = nil,
        blobID: String? = nil,
        directURLs: [String]? = nil,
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
        guard byteSize > 0, byteSize <= ClipClient.maxLANBlobBytes else { return items }

        let cleanedDevice = deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDevice = (cleanedDevice?.isEmpty == false) ? cleanedDevice : nil

        let existing = remoteID.flatMap { rid in items.first { $0.remoteID == rid } }
        let entryID = existing?.id ?? UUID()
        var savedName = existing?.mediaFileName.flatMap { mediaStore.exists($0) ? $0 : nil }
        if savedName == nil, let fileURL {
            savedName = mediaStore.saveFile(from: fileURL, mime: mime, filename: filename, id: entryID)
        }

        if let rid = remoteID {
            items.removeAll { $0.remoteID == rid }
        }
        let entry = ClipboardHistoryItem(
            id: entryID,
            remoteID: remoteID,
            kind: .file,
            text: "",
            mime: mime,
            filename: filename,
            mediaFileName: savedName,
            byteSize: byteSize,
            width: width,
            height: height,
            duration: duration,
            thumbnailBase64: thumbnailBase64,
            blobID: blobID,
            lanOnly: true,
            directURLs: directURLs,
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

    /// Imports a downloaded blob file into `mediaStore` and updates the matching history item's `mediaFileName`.
    @discardableResult
    public func attachDownloadedMedia(
        forItemID itemID: UUID,
        fileURL: URL,
        filename: String? = nil,
        groupID: String? = nil
    ) -> [ClipboardHistoryItem] {
        var items = load(groupID: groupID)
        guard let idx = items.firstIndex(where: { $0.id == itemID }) else { return items }
        let effectiveFilename = filename ?? items[idx].filename
        guard let savedName = mediaStore.saveFile(
            from: fileURL,
            mime: items[idx].mime,
            filename: effectiveFilename,
            id: itemID
        ) else {
            return items
        }
        items[idx].mediaFileName = savedName
        if items[idx].byteSize == nil,
           let size = try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize {
            items[idx].byteSize = size
        }
        save(items, groupID: groupID)
        return items
    }

    /// Clears `mediaFileName` if the cached file was evicted from disk so the item can be re-downloaded.
    @discardableResult
    public func reconcileMissingMedia(forItemID itemID: UUID, groupID: String? = nil) -> [ClipboardHistoryItem] {
        var items = load(groupID: groupID)
        guard let idx = items.firstIndex(where: { $0.id == itemID }),
              let name = items[idx].mediaFileName,
              !mediaStore.exists(name)
        else { return items }
        items[idx].mediaFileName = nil
        save(items, groupID: groupID)
        return items
    }
}
