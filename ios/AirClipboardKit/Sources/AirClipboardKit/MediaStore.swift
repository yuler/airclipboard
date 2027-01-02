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

    private static func excludeFromBackupAndProtect(_ url: URL) {
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
        #if os(iOS)
        try? FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: url.path
        )
        #endif
    }

    /// Saves `data` to disk and returns the relative filename (never an absolute path).
    public func save(_ data: Data, mime: String?, filename: String?, id: UUID = UUID()) -> String? {
        let dir = mediaDirectory
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            Self.excludeFromBackupAndProtect(dir)
            let ext = Self.fileExtension(mime: mime, filename: filename)
            let name = "\(id.uuidString.lowercased()).\(ext)"
            let dest = dir.appending(path: name)
            #if os(iOS)
            try data.write(to: dest, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: dest, options: .atomic)
            #endif
            Self.excludeFromBackupAndProtect(dest)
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
            Self.excludeFromBackupAndProtect(dir)
            let ext = Self.fileExtension(mime: mime, filename: filename ?? sourceURL.lastPathComponent)
            let name = "\(id.uuidString.lowercased()).\(ext)"
            let dest = dir.appending(path: name)
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.copyItem(at: sourceURL, to: dest)
            try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: dest.path)
            Self.excludeFromBackupAndProtect(dest)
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

    /// Returns a file URL using the sanitized `originalFilename` (hard-linked or copied into a deterministic
    /// temporary subfolder) so Quick Look, Open-In menus, and Share sheets display the original filename instead
    /// of the internal `<uuid>.<ext>` cache name.
    public func shareableURL(for mediaFileName: String, originalFilename: String?) -> URL? {
        guard let source = url(for: mediaFileName),
              FileManager.default.fileExists(atPath: source.path)
        else { return nil }

        guard let cleanName = Self.sanitizedFilename(originalFilename, fallbackExtension: source.pathExtension) else {
            return source
        }

        let fm = FileManager.default
        let stem = (mediaFileName as NSString).deletingPathExtension
        let folder = fm.temporaryDirectory
            .appending(path: "AirClipboardShare", directoryHint: .isDirectory)
            .appending(path: stem.isEmpty ? UUID().uuidString : stem, directoryHint: .isDirectory)
        let dest = folder.appending(path: cleanName)

        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            // This is called from SwiftUI view bodies, so reuse an existing link/copy instead of
            // deleting and recreating it on every render (which could race an open Quick Look,
            // Open-In menu, or Share sheet that is reading the same path).
            if fm.fileExists(atPath: dest.path) {
                if Self.isSameFile(source, dest) {
                    return dest
                }
                try fm.removeItem(at: dest)
            }
            do {
                try fm.linkItem(at: source, to: dest)
            } catch {
                try fm.copyItem(at: source, to: dest)
            }
            return dest
        } catch {
            return source
        }
    }

    /// True when `dest` is a hard link to `source`, or a copy with the same size and modification date.
    private static func isSameFile(_ source: URL, _ dest: URL) -> Bool {
        let keys: Set<URLResourceKey> = [.fileResourceIdentifierKey, .fileSizeKey, .contentModificationDateKey]
        guard let src = try? source.resourceValues(forKeys: keys),
              let dst = try? dest.resourceValues(forKeys: keys)
        else { return false }
        if let srcID = src.fileResourceIdentifier as? NSObject,
           let dstID = dst.fileResourceIdentifier as? NSObject,
           srcID.isEqual(dstID) {
            return true
        }
        guard let srcSize = src.fileSize, let dstSize = dst.fileSize, srcSize == dstSize,
              let srcDate = src.contentModificationDate, let dstDate = dst.contentModificationDate
        else { return false }
        return abs(srcDate.timeIntervalSince(dstDate)) < 1
    }

    static func sanitizedFilename(_ filename: String?, fallbackExtension: String) -> String? {
        guard let raw = filename?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        let base = (raw as NSString).lastPathComponent
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !base.isEmpty, base != ".", base != ".." else { return nil }

        let existingExt = (base as NSString).pathExtension
        if existingExt.isEmpty && !fallbackExtension.isEmpty {
            return "\(base).\(fallbackExtension)"
        }
        return base
    }

    public func exists(_ mediaFileName: String) -> Bool {
        guard let fileURL = url(for: mediaFileName) else { return false }
        return FileManager.default.fileExists(atPath: fileURL.path)
    }

    public func load(_ mediaFileName: String) -> Data? {
        guard let fileURL = url(for: mediaFileName) else { return nil }
        return try? Data(contentsOf: fileURL)
    }

    private func deleteShareFolder(for mediaFileName: String) {
        let stem = (mediaFileName as NSString).deletingPathExtension
        guard !stem.isEmpty, !stem.contains("/"), !stem.contains("..") else { return }
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "AirClipboardShare", directoryHint: .isDirectory)
            .appending(path: stem, directoryHint: .isDirectory)
        try? FileManager.default.removeItem(at: folder)
    }

    public func delete(_ mediaFileName: String) {
        guard let fileURL = url(for: mediaFileName) else { return }
        try? FileManager.default.removeItem(at: fileURL)
        deleteShareFolder(for: mediaFileName)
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
                deleteShareFolder(for: file.name)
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
        case "audio/mpeg", "audio/mp3": return "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a": return "m4a"
        case "audio/wav", "audio/x-wav", "audio/wave": return "wav"
        case "audio/flac", "audio/x-flac": return "flac"
        case "audio/aac": return "aac"
        case "audio/ogg": return "ogg"
        case "application/pdf": return "pdf"
        case "application/msword": return "doc"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document": return "docx"
        case "application/vnd.ms-excel": return "xls"
        case "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": return "xlsx"
        case "application/vnd.ms-powerpoint": return "ppt"
        case "application/vnd.openxmlformats-officedocument.presentationml.presentation": return "pptx"
        case "application/rtf", "text/rtf": return "rtf"
        case "text/csv": return "csv"
        case "text/markdown": return "md"
        case "application/zip": return "zip"
        case "application/x-tar": return "tar"
        case "application/gzip": return "gz"
        case "text/plain": return "txt"
        case "application/json": return "json"
        default: return "bin"
        }
    }
}
