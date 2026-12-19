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
}
