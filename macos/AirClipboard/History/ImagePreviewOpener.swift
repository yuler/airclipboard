import AppKit
import Foundation

enum ImagePreviewOpener {
    static let previewBundleIdentifier = "com.apple.Preview"

    static var defaultPreviewDirectory: URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent(AppIdentity.previewDirectoryName(), isDirectory: true)
    }

    static func resolvedFilename(filename: String?, mime: String?, date: Date = Date()) -> String {
        let suggested = MediaFormatters.suggestedFilename(filename: filename, mime: mime, date: date)
        if !URL(fileURLWithPath: suggested).pathExtension.isEmpty {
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
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        let preferred = resolvedFilename(filename: filename, mime: mime, date: date)
        let dest = MediaFormatters.uniqueURL(in: directory, preferredFilename: preferred, fileManager: fileManager)
        try data.write(to: dest, options: [.atomic])
        return dest
    }

    @MainActor
    static func openInPreview(fileURL: URL) {
        let workspace = NSWorkspace.shared
        if let previewAppURL = workspace.urlForApplication(withBundleIdentifier: previewBundleIdentifier) {
            let config = NSWorkspace.OpenConfiguration()
            config.activates = true
            workspace.open([fileURL], withApplicationAt: previewAppURL, configuration: config) { _, error in
                if error != nil {
                    DispatchQueue.main.async {
                        workspace.open(fileURL)
                    }
                }
            }
            return
        }
        workspace.open(fileURL)
    }
}
