import AppKit
import Foundation

enum MediaFormatters {
    static func formatLabel(mime: String?) -> String {
        switch (mime ?? "").lowercased() {
        case "image/png": return "PNG"
        case "image/jpeg", "image/jpg": return "JPEG"
        case "image/gif": return "GIF"
        case "image/webp": return "WEBP"
        case "image/heic": return "HEIC"
        case "image/tiff": return "TIFF"
        default: return "Image"
        }
    }

    static func fileExtension(for mime: String?) -> String {
        switch (mime ?? "").lowercased() {
        case "image/png": return "png"
        case "image/jpeg", "image/jpg": return "jpg"
        case "image/gif": return "gif"
        case "image/webp": return "webp"
        case "image/heic": return "heic"
        case "image/tiff": return "tiff"
        default: return "png"
        }
    }

    static func formattedByteSize(_ bytes: Int?) -> String? {
        guard let bytes, bytes > 0 else { return nil }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: Int64(bytes))
    }

    static func imageSummary(mime: String?, width: Int?, height: Int?, byteSize: Int?) -> String {
        var parts: [String] = [formatLabel(mime: mime)]
        if let w = width, let h = height, w > 0, h > 0 {
            parts.append("\(w)×\(h)")
        }
        if let size = formattedByteSize(byteSize) {
            parts.append(size)
        }
        return parts.joined(separator: " · ")
    }

    static func compactImageSummary(
        filename: String?,
        mime: String?,
        width: Int?,
        height: Int?,
        byteSize: Int?
    ) -> String {
        let trimmed = (filename ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [String] = [trimmed.isEmpty ? String(localized: "Image") : trimmed]
        if let w = width, let h = height, w > 0, h > 0 {
            parts.append("\(w)×\(h)")
        }
        if let size = formattedByteSize(byteSize) {
            parts.append(size)
        }
        return parts.joined(separator: " · ")
    }

    static func compactFileSummary(filename: String?, byteSize: Int?) -> String {
        let trimmed = (filename ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var parts: [String] = [trimmed.isEmpty ? String(localized: "File") : trimmed]
        if let size = formattedByteSize(byteSize) {
            parts.append(size)
        }
        return parts.joined(separator: " · ")
    }

    static func compactRelativeTime(from unixSeconds: Int64, now: Date = Date()) -> String {
        guard unixSeconds > 0 else { return "" }
        let diff = max(0, Int(now.timeIntervalSince1970) - Int(unixSeconds))
        if diff < 60 { return "\(diff)s" }
        let mins = diff / 60
        if mins < 60 { return "\(mins)m" }
        let hours = mins / 60
        if hours < 24 { return "\(hours)h" }
        return "\(hours / 24)d"
    }

    static func suggestedFilename(filename: String?, mime: String?, date: Date = Date()) -> String {
        let trimmed = (filename ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let base = URL(fileURLWithPath: trimmed).lastPathComponent
            if !base.isEmpty && base != "." && base != ".." {
                return base
            }
        }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyyMMdd-HHmmss"
        let ext = fileExtension(for: mime)
        return "airclipboard-\(fmt.string(from: date)).\(ext)"
    }

    static func uniqueURL(in directory: URL, preferredFilename: String, fileManager: FileManager = .default) -> URL {
        let preferred = directory.appendingPathComponent(preferredFilename)
        if !fileManager.fileExists(atPath: preferred.path) {
            return preferred
        }
        let ext = preferred.pathExtension
        let stem = preferred.deletingPathExtension().lastPathComponent
        for n in 2...999 {
            let candidateName = ext.isEmpty ? "\(stem) (\(n))" : "\(stem) (\(n)).\(ext)"
            let candidate = directory.appendingPathComponent(candidateName)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return directory.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(6)).\(ext)")
    }

    static func makeThumbnail(from data: Data, maxPixelSize: CGFloat = 128) -> NSImage? {
        if let cg = HistoryStorage.orientedCGImage(from: data, maxPixelSize: maxPixelSize) {
            return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
        }
        guard let image = NSImage(data: data) else { return nil }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let longest = max(size.width, size.height)
        guard longest > maxPixelSize else { return image }

        let scale = maxPixelSize / longest
        let targetSize = NSSize(width: max(1, round(size.width * scale)), height: max(1, round(size.height * scale)))
        let thumb = NSImage(size: targetSize)
        thumb.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(origin: .zero, size: targetSize), from: .zero, operation: .copy, fraction: 1.0)
        thumb.unlockFocus()
        return thumb
    }
}
