import Foundation

/// Persists decoded image, video, and file blobs on disk inside the App Group container (`.../Media/<uuid>.<ext>`)
/// with a 500 MiB LRU cache cap so large binary payloads are never stored in `UserDefaults`.
public struct ClipboardMediaStore: Sendable {
    public static let defaultMaxTotalBytes: Int64 = 500 * 1024 * 1024

    private let suite: String?
    private let customDirectory: URL?
    public let maxTotalBytes: Int64

    public init(
        suite: String? = AppGroup.id,
        directory: URL? = nil,
        maxTotalBytes: Int64 = ClipboardMediaStore.defaultMaxTotalBytes
    ) {
        self.suite = suite
        self.customDirectory = directory
        self.maxTotalBytes = maxTotalBytes
    }

    public var mediaDirectory: URL {
        if let customDirectory {
            return customDirectory
        }
        if let suite,
           let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suite) {
            return container.appending(path: "Media", directoryHint: .isDirectory)
        }
        let fallbackName = suite?.replacingOccurrences(of: "/", with: "_") ?? "default"
        return FileManager.default.temporaryDirectory
            .appending(path: "AirClipboardMedia", directoryHint: .isDirectory)
            .appending(path: fallbackName, directoryHint: .isDirectory)
    }

    /// Saves `data` to disk and returns the relative filename (never an absolute path).
    public func save(_ data: Data, mime: String?, filename: String?, id: UUID = UUID()) -> String? {
        let dir = mediaDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = Self.fileExtension(mime: mime, filename: filename)
            let name = "\(id.uuidString.lowercased()).\(ext)"
            let dest = dir.appending(path: name)
            try data.write(to: dest, options: .atomic)
            evictIfNeeded(excluding: name)
            return name
        } catch {
            return nil
        }
    }

    /// Imports an on-disk file into the media store without loading it into memory.
    /// Returns the relative filename stored inside `mediaDirectory`.
    public func saveFile(from sourceURL: URL, mime: String?, filename: String?, id: UUID = UUID()) -> String? {
        let dir = mediaDirectory
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
            let ext = Self.fileExtension(mime: mime, filename: filename ?? sourceURL.lastPathComponent)
            let name = "\(id.uuidString.lowercased()).\(ext)"
            let dest = dir.appending(path: name)
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.copyItem(at: sourceURL, to: dest)
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: dest.path)
            evictIfNeeded(excluding: name)
            return name
        } catch {
            return nil
        }
    }

    public func url(for mediaFileName: String) -> URL? {
        guard !mediaFileName.isEmpty,
              !mediaFileName.contains("/"),
              !mediaFileName.contains("\\"),
              !mediaFileName.contains("..")
        else { return nil }
        return mediaDirectory.appending(path: mediaFileName)
    }

    public func exists(_ mediaFileName: String) -> Bool {
        guard let fileURL = url(for: mediaFileName) else { return false }
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    public func load(_ mediaFileName: String) -> Data? {
        guard let fileURL = url(for: mediaFileName) else { return nil }
        return try? Data(contentsOf: fileURL)
    }

    public func delete(_ mediaFileName: String) {
        guard let fileURL = url(for: mediaFileName) else { return }
        try? FileManager.default.removeItem(at: fileURL)
    }

    public func deleteAll(mediaFileNames: [String]) {
        for name in mediaFileNames {
            delete(name)
        }
    }

    /// Enforces `maxTotalBytes` by evicting oldest files (by modification date) excluding `protectedFileName`.
    public func evictIfNeeded(excluding protectedFileName: String? = nil) {
        guard maxTotalBytes > 0 else { return }
        let fm = FileManager.default
        let dir = mediaDirectory
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .fileSizeKey, .contentModificationDateKey]
        guard let entries = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: Array(keys),
            options: [.skipsHiddenFiles]
        ) else { return }

        struct FileInfo {
            let url: URL
            let name: String
            let size: Int64
            let modified: Date
        }

        var files: [FileInfo] = []
        var totalBytes: Int64 = 0
        for fileURL in entries {
            guard let values = try? fileURL.resourceValues(forKeys: keys),
                  values.isRegularFile == true
            else { continue }
            let size = Int64(values.fileSize ?? 0)
            let modified = values.contentModificationDate ?? .distantPast
            totalBytes += size
            files.append(FileInfo(url: fileURL, name: fileURL.lastPathComponent, size: size, modified: modified))
        }

        guard totalBytes > maxTotalBytes else { return }
        files.sort { $0.modified < $1.modified }

        for file in files {
            guard totalBytes > maxTotalBytes else { break }
            if let protectedFileName, file.name == protectedFileName { continue }
            if (try? fm.removeItem(at: file.url)) != nil {
                totalBytes -= file.size
            }
        }
    }

    static func fileExtension(mime: String?, filename: String?) -> String {
        if let filename {
            let ext = (filename as NSString).pathExtension
                .lowercased()
                .filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
            if !ext.isEmpty && ext.count <= 10 {
                return ext
            }
        }
        switch mime?.lowercased() {
        case "image/png": return "png"
        case "image/jpeg", "image/jpg": return "jpg"
        case "image/webp": return "webp"
        case "image/gif": return "gif"
        case "image/heic": return "heic"
        case "video/mp4": return "mp4"
        case "video/quicktime": return "mov"
        case "video/webm": return "webm"
        case "application/pdf": return "pdf"
        case "application/zip": return "zip"
        case "application/x-tar": return "tar"
        case "application/gzip": return "gz"
        case "text/plain": return "txt"
        case "application/json": return "json"
        default: return "bin"
        }
    }
}
