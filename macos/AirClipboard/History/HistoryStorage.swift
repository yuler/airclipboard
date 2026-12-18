import AppKit
import Foundation

/// Disk persistence and local media file cache for `ClipboardHistoryStore`.
struct HistoryStorage {
    let storageURL: URL
    let mediaDirectoryURL: URL

    init(storageURL: URL) {
        self.storageURL = storageURL
        self.mediaDirectoryURL = storageURL
            .deletingLastPathComponent()
            .appendingPathComponent("local-media", isDirectory: true)
    }

    func loadItems(maxItems: Int) -> [HistoryItem] {
        guard FileManager.default.fileExists(atPath: storageURL.path) else { return [] }
        do {
            let data = try Data(contentsOf: storageURL)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            let decoded = try decoder.decode([HistoryItem].self, from: data)
            return Array(decoded.prefix(maxItems))
        } catch {
            return []
        }
    }

    func saveItems(_ items: [HistoryItem]) {
        do {
            let dir = storageURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(items)
            try data.write(to: storageURL, options: [.atomic])
            try FileManager.default.setAttributes(
                [.posixPermissions: 0o600],
                ofItemAtPath: storageURL.path
            )
        } catch {
            // Non-fatal: keep in-memory history intact.
        }
    }

    func writeMediaFile(id: UUID, mime: String, data: Data) -> String? {
        let ext = mime == "image/jpeg" ? "jpg" : "png"
        let fileURL = mediaDirectoryURL.appendingPathComponent("\(id.uuidString).\(ext)")
        do {
            try FileManager.default.createDirectory(at: mediaDirectoryURL, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: [.atomic])
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
            return fileURL.path
        } catch {
            return nil
        }
    }

    func removeMediaFileIfManaged(path: String?) {
        guard let path, path.hasPrefix(mediaDirectoryURL.path) else { return }
        try? FileManager.default.removeItem(atPath: path)
    }

    func removeAllPersistedFiles() {
        try? FileManager.default.removeItem(at: storageURL)
        try? FileManager.default.removeItem(at: mediaDirectoryURL)
    }

    static func extractImage(from pasteboard: NSPasteboard, jpegType: NSPasteboard.PasteboardType) -> (Data, String)? {
        if let png = pasteboard.data(forType: .png), !png.isEmpty {
            return (png, "image/png")
        }
        if let jpeg = pasteboard.data(forType: jpegType), !jpeg.isEmpty {
            return (jpeg, "image/jpeg")
        }
        if let tiff = pasteboard.data(forType: .tiff), !tiff.isEmpty,
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]),
           !png.isEmpty {
            return (png, "image/png")
        }
        return nil
    }

    static func imageDimensions(from data: Data) -> (Int?, Int?) {
        guard let rep = NSBitmapImageRep(data: data) else { return (nil, nil) }
        return (rep.pixelsWide > 0 ? rep.pixelsWide : nil, rep.pixelsHigh > 0 ? rep.pixelsHigh : nil)
    }
}
