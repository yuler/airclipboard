import AppKit
import Foundation

extension ClipboardHistoryStore {
    func imageCacheKey(for item: HistoryItem) -> NSString {
        if let remoteID = item.remoteID, !remoteID.isEmpty {
            return Self.remoteImageCacheKey(for: remoteID)
        }
        return (item.contentHash ?? item.id.uuidString) as NSString
    }

    static func remoteImageCacheKey(for remoteID: String) -> NSString {
        "remote:\(remoteID)" as NSString
    }

    func thumbnail(for remoteID: String?) -> NSImage? {
        guard let remoteID else { return nil }
        return thumbnails[remoteID]
    }

    func storeThumbnail(_ image: NSImage, for remoteID: String) {
        thumbnails[remoteID] = image
    }

    func pruneThumbnails(keeping validIDs: Set<String>) {
        thumbnails = thumbnails.filter { validIDs.contains($0.key) }
    }

    func remoteImage(for remoteID: String?) -> NSImage? {
        guard let remoteID, !remoteID.isEmpty else { return nil }
        return imageCache.object(forKey: Self.remoteImageCacheKey(for: remoteID))
    }

    func storeRemoteImage(_ image: NSImage, for remoteID: String) {
        guard !remoteID.isEmpty else { return }
        imageCache.setObject(image, forKey: Self.remoteImageCacheKey(for: remoteID))
        remoteImageRevision &+= 1
    }

    func imageData(for item: HistoryItem) -> Data? {
        if let mem = inMemoryImages[item.id] { return mem }
        if let path = item.imagePath, !path.isEmpty {
            return try? Data(contentsOf: URL(fileURLWithPath: path))
        }
        return nil
    }

    func image(for item: HistoryItem) -> NSImage? {
        guard item.kind == .image else { return nil }
        let cacheKey = imageCacheKey(for: item)
        if let cached = imageCache.object(forKey: cacheKey) { return cached }
        guard let data = imageData(for: item), let img = HistoryStorage.orientedNSImage(from: data) else { return nil }
        imageCache.setObject(img, forKey: cacheKey)
        return img
    }

    func videoThumbnail(for item: HistoryItem) -> NSImage? {
        guard item.isFile else { return nil }
        if let remoteID = item.remoteID, let cached = thumbnails[remoteID] {
            return cached
        }
        let cacheKey = "vthumb:\(item.remoteID ?? item.id.uuidString)" as NSString
        if let cached = imageCache.object(forKey: cacheKey) {
            return cached
        }
        guard let b64 = item.thumbnailBase64, !b64.isEmpty,
              let img = FileMetadataHelper.thumbnailImage(fromBase64: b64) else {
            return nil
        }
        imageCache.setObject(img, forKey: cacheKey)
        return img
    }

    // MARK: Finder File Capture

    func handleFinderFileCopy(from pasteboard: NSPasteboard) {
        let urls = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
        guard !urls.isEmpty else { return }

        if urls.count == 1, let url = urls.first {
            guard let info = FileMetadataHelper.inspectSingleFile(at: url) else { return }
            if info.isImage, let data = try? Data(contentsOf: url), !data.isEmpty {
                recordImage(
                    data: data,
                    mime: info.mime,
                    filename: info.filename,
                    source: localSourceName,
                    isLocal: true
                )
                return
            }
            recordFileReference(info: info, source: localSourceName, isLocal: true)
            return
        }

        // Multi-file Finder ⌘C: record as a local batch without auto-broadcasting.
        let inspected = urls.prefix(20).compactMap { FileMetadataHelper.inspectSingleFile(at: $0) }
        guard !inspected.isEmpty else { return }
        let batchID = "local-\(UUID().uuidString.prefix(12).lowercased())"
        let total = inspected.count
        let ts = Date()
        for (idx, info) in inspected.enumerated() {
            recordFileReference(
                info: info,
                source: localSourceName,
                isLocal: true,
                timestamp: ts,
                batchID: batchID,
                batchIndex: idx,
                batchTotal: total
            )
        }
    }

    func recordFileReference(
        info: FileMetadataHelper.InspectedFile,
        source: String? = nil,
        isLocal: Bool = true,
        timestamp: Date = Date(),
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil
    ) {
        let resolvedSource = source ?? localSourceName
        let path = info.url.path

        if let first = localItems.first,
           first.kind == .file,
           first.imagePath == path,
           first.byteSize == info.byteSize,
           first.source == resolvedSource,
           first.isLocal == isLocal {
            return
        }

        localItems.removeAll { $0.kind == .file && $0.imagePath == path }

        let id = UUID()
        let entry = HistoryItem(
            id: id,
            kind: .file,
            mime: info.mime,
            filename: info.filename,
            byteSize: info.byteSize,
            lanOnly: info.byteSize > FileMetadataHelper.maxInlineMediaBytes,
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal,
            imagePath: path,
            source: resolvedSource,
            isLocal: isLocal,
            origin: .localOnly,
            timestamp: timestamp
        )
        localItems.insert(entry, at: 0)
        trimLocalItemsIfNeeded()
        rebuildMergedItems()
        saveToDiskIfNeeded()

        if info.isVideo {
            let fileURL = info.url
            Task { [weak self] in
                let meta = await Task.detached(priority: .utility) {
                    await FileMetadataHelper.extractVideoMetadata(from: fileURL)
                }.value
                self?.updateVideoMetadata(itemID: id, metadata: meta)
            }
        }
    }

    func updateVideoMetadata(itemID: UUID, metadata: FileMetadataHelper.VideoMetadata) {
        guard let idx = localItems.firstIndex(where: { $0.id == itemID }) else { return }
        let old = localItems[idx]
        guard metadata.duration != nil || metadata.width != nil || metadata.thumbnailBase64 != nil else {
            return
        }
        let updated = HistoryItem(
            id: old.id,
            remoteID: old.remoteID,
            kind: old.kind,
            text: old.text,
            mime: old.mime,
            filename: old.filename,
            byteSize: old.byteSize,
            width: metadata.width ?? old.width,
            height: metadata.height ?? old.height,
            duration: metadata.duration ?? old.duration,
            thumbnailBase64: metadata.thumbnailBase64 ?? old.thumbnailBase64,
            blobID: old.blobID,
            lanOnly: old.lanOnly,
            directURLs: old.directURLs,
            imagePath: old.imagePath,
            contentHash: old.contentHash,
            source: old.source,
            isLocal: old.isLocal,
            origin: old.origin,
            timestamp: old.timestamp
        )
        localItems[idx] = updated
        if let b64 = updated.thumbnailBase64, let img = FileMetadataHelper.thumbnailImage(fromBase64: b64) {
            let cacheKey = "vthumb:\(updated.id.uuidString)" as NSString
            imageCache.setObject(img, forKey: cacheKey)
        }
        rebuildMergedItems()
        saveToDiskIfNeeded()
    }

    func cacheDiskImagesInMemory() {
        localItems = localItems.map { item in
            guard item.kind == .image, let path = item.imagePath,
                  let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return item }
            inMemoryImages[item.id] = data
            return HistoryItem(
                id: item.id, remoteID: item.remoteID, kind: item.kind, text: item.text,
                mime: item.mime, filename: item.filename, byteSize: item.byteSize,
                width: item.width, height: item.height, imagePath: nil,
                contentHash: item.contentHash, source: item.source,
                isLocal: item.isLocal, origin: item.origin, timestamp: item.timestamp
            )
        }
    }

    func persistInMemoryImagesToDisk() {
        localItems = localItems.map { item in
            guard item.kind == .image, item.imagePath == nil, let data = inMemoryImages[item.id] else { return item }
            let path = storage.writeMediaFile(id: item.id, mime: item.mime ?? "image/png", data: data)
            if path != nil { inMemoryImages.removeValue(forKey: item.id) }
            return HistoryItem(
                id: item.id, remoteID: item.remoteID, kind: item.kind, text: item.text,
                mime: item.mime, filename: item.filename, byteSize: item.byteSize,
                width: item.width, height: item.height, imagePath: path,
                contentHash: item.contentHash, source: item.source,
                isLocal: item.isLocal, origin: item.origin, timestamp: item.timestamp
            )
        }
    }
}
