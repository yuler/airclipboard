import AppKit
import Foundation
import ImageIO

enum ImagePreviewOpener {
    static let previewBundleIdentifier = "com.apple.Preview"

    private static let safeImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp",
    ]

    static var defaultPreviewDirectory: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(AppIdentity.previewDirectoryName(), isDirectory: true)
    }

    static func resolvedFilename(filename: String?, mime: String?, date: Date = Date()) -> String {
        let suggested = MediaFormatters.suggestedFilename(filename: filename, mime: mime, date: date)
        let ext = URL(fileURLWithPath: suggested).pathExtension.lowercased()
        if !ext.isEmpty && safeImageExtensions.contains(ext) {
            return suggested
        }
        return "\(suggested).\(MediaFormatters.fileExtension(for: mime))"
    }

    static func writeTemporaryPreviewFile(
        data: Data,
        filename: String?,
        mime: String?,
        date: Date = Date(),
        directory: URL = defaultPreviewDirectory,
        fileManager: FileManager = .default
    ) throws -> URL {
        try fileManager.createDirectory(
            at: directory,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        let preferred = resolvedFilename(filename: filename, mime: mime, date: date)
        let dest = MediaFormatters.uniqueURL(in: directory, preferredFilename: preferred, fileManager: fileManager)
        try HistoryStorage.writePrivateAtomic(data: data, to: dest)
        FileQuarantine.apply(to: dest)
        return dest
    }

    static func cleanupPreviewDirectory(
        directory: URL = defaultPreviewDirectory,
        fileManager: FileManager = .default
    ) {
        try? fileManager.removeItem(at: directory)
    }

    @MainActor
    static func openInPreview(fileURL: URL) {
        let workspace = NSWorkspace.shared
        // Never fall back to workspace.open(fileURL) on untrusted preview files, as
        // LaunchServices may execute non-image handlers.
        guard let previewAppURL = workspace.urlForApplication(withBundleIdentifier: previewBundleIdentifier) else {
            workspace.activateFileViewerSelecting([fileURL])
            return
        }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        workspace.open([fileURL], withApplicationAt: previewAppURL, configuration: config) { _, _ in }
    }
}

enum FileQuarantine {
    /// Applies macOS Gatekeeper quarantine metadata to files received from remote peers.
    static func apply(to url: URL) {
        let value = "0081;\(String(Int(Date().timeIntervalSince1970), radix: 16));AirClipboard;"
        _ = value.withCString { cstr in
            setxattr(url.path, "com.apple.quarantine", cstr, strlen(cstr), 0, 0)
        }
    }
}
