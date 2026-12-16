import Foundation

/// Persists decoded image and file blobs on disk inside the App Group container (`.../Media/<uuid>.<ext>`)
/// so large binary payloads are never stored in `UserDefaults`.
public struct ClipboardMediaStore: Sendable {
    private let suite: String?
    private let customDirectory: URL?

    public init(suite: String? = AppGroup.id, directory: URL? = nil) {
        self.suite = suite
        self.customDirectory = directory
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
        case "application/pdf": return "pdf"
        case "text/plain": return "txt"
        case "application/json": return "json"
        default: return "bin"
        }
    }
}
