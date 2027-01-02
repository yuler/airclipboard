import AppKit
import Foundation
import ImageIO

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

    static let maxDecodedPixelEdge: Int = 4096

    /// Writes `data` to `dest` atomically via a `0600` temp file in the same directory
    /// so sensitive files are never created with world-readable default permissions.
    static func writePrivateAtomic(data: Data, to dest: URL) throws {
        let dir = dest.deletingLastPathComponent()
        try FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let tmp = dir.appendingPathComponent(".tmp-\(UUID().uuidString)")
        let fd = Darwin.open(tmp.path, O_CREAT | O_EXCL | O_WRONLY, 0o600)
        guard fd >= 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
        var closed = false
        defer {
            if !closed { Darwin.close(fd) }
            try? FileManager.default.removeItem(at: tmp)
        }
        var written = 0
        try data.withUnsafeBytes { raw in
            guard let base = raw.baseAddress else { return }
            while written < data.count {
                let n = Darwin.write(fd, base + written, data.count - written)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
                }
                written += n
            }
        }
        Darwin.close(fd)
        closed = true
        if Darwin.rename(tmp.path, dest.path) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    func saveItems(_ items: [HistoryItem]) {
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let data = try encoder.encode(items)
            try Self.writePrivateAtomic(data: data, to: storageURL)
        } catch {
            // Non-fatal: keep in-memory history intact.
        }
    }

    func writeMediaFile(id: UUID, mime: String, data: Data) -> String? {
        let ext = mime == "image/jpeg" ? "jpg" : "png"
        let fileURL = mediaDirectoryURL.appendingPathComponent("\(id.uuidString).\(ext)")
        do {
            try Self.writePrivateAtomic(data: data, to: fileURL)
            return fileURL.path
        } catch {
            return nil
        }
    }

    func removeMediaFileIfManaged(path: String?) {
        guard let path else { return }
        let cleanDir = mediaDirectoryURL.standardizedFileURL.path + "/"
        let cleanPath = URL(fileURLWithPath: path).standardizedFileURL.path
        guard cleanPath.hasPrefix(cleanDir) else { return }
        try? FileManager.default.removeItem(atPath: cleanPath)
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
            if exifOrientation(from: jpeg) != 1,
               let baked = pngDataBakingOrientation(from: jpeg), !baked.isEmpty {
                return (baked, "image/png")
            }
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

    static func exifOrientation(from data: Data) -> Int {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let orientation = props[kCGImagePropertyOrientation] as? Int,
              (1...8).contains(orientation) else {
            return 1
        }
        return orientation
    }

    static func orientedCGImage(from data: Data, maxPixelSize: CGFloat? = nil) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        var options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        if let maxPixelSize, maxPixelSize > 0 {
            options[kCGImageSourceThumbnailMaxPixelSize] = min(Int(ceil(maxPixelSize)), maxDecodedPixelEdge)
        } else if let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let w = props[kCGImagePropertyPixelWidth] as? Int,
                  let h = props[kCGImagePropertyPixelHeight] as? Int,
                  max(w, h) > 0 {
            options[kCGImageSourceThumbnailMaxPixelSize] = min(max(w, h), maxDecodedPixelEdge)
        } else {
            options[kCGImageSourceThumbnailMaxPixelSize] = maxDecodedPixelEdge
        }
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    static func orientedNSImage(from data: Data) -> NSImage? {
        if let cg = orientedCGImage(from: data) {
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        return NSImage(data: data)
    }

    static func pngDataBakingOrientation(from data: Data) -> Data? {
        guard let cg = orientedCGImage(from: data) else { return nil }
        let rep = NSBitmapImageRep(cgImage: cg)
        return rep.representation(using: .png, properties: [:])
    }

    static func imageDimensions(from data: Data) -> (Int?, Int?) {
        if let source = CGImageSourceCreateWithData(data as CFData, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           var w = props[kCGImagePropertyPixelWidth] as? Int,
           var h = props[kCGImagePropertyPixelHeight] as? Int,
           w > 0, h > 0 {
            let orientation = (props[kCGImagePropertyOrientation] as? Int) ?? 1
            if (5...8).contains(orientation) {
                swap(&w, &h)
            }
            return (w, h)
        }
        guard let rep = NSBitmapImageRep(data: data) else { return (nil, nil) }
        return (rep.pixelsWide > 0 ? rep.pixelsWide : nil, rep.pixelsHigh > 0 ? rep.pixelsHigh : nil)
    }
}
