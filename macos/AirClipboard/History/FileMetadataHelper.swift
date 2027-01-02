import AppKit
import AVFoundation
import Foundation
import UniformTypeIdentifiers

enum FileMetadataHelper {
    static let maxLANFileBytes = 1024 * 1024 * 1024 // 1,073,741,824 (1 GiB)
    static let maxInlineMediaBytes = 4 * 1024 * 1024 // 4,194,304 (4 MiB)
    static let maxThumbnailBytes = 32 * 1024 // 32,768 (32 KiB)

    private static let archiveExtensions: Set<String> = [
        "zip", "gz", "gzip", "tgz", "tar", "7z", "rar", "xz", "bz2", "tbz2",
    ]

    private static let archiveMIMEs: Set<String> = [
        "application/zip",
        "application/x-zip-compressed",
        "application/gzip",
        "application/x-gzip",
        "application/x-tar",
        "application/x-7z-compressed",
        "application/vnd.rar",
        "application/x-rar-compressed",
        "application/x-bzip2",
        "application/x-xz",
    ]

    struct InspectedFile: Sendable, Equatable {
        let url: URL
        let filename: String
        let mime: String
        let byteSize: Int
        let isImage: Bool
        let isVideo: Bool
        let isArchive: Bool
    }

    struct VideoMetadata: Sendable, Equatable {
        let duration: Double?
        let width: Int?
        let height: Int?
        let thumbnailBase64: String?
    }

    static func inspectSingleFile(at url: URL) -> InspectedFile? {
        guard url.isFileURL, !url.hasDirectoryPath else { return nil }
        let path = url.path
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir), !isDir.boolValue else {
            return nil
        }

        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentTypeKey]
        let values = try? url.resourceValues(forKeys: keys)
        if values?.isDirectory == true || values?.isPackage == true {
            return nil
        }

        let utType = values?.contentType ?? UTType(filenameExtension: url.pathExtension)
        let mime = utType?.preferredMIMEType ?? "application/octet-stream"
        let byteSize: Int
        if let size = values?.fileSize {
            byteSize = size
        } else if let attrs = try? FileManager.default.attributesOfItem(atPath: path),
                  let num = attrs[.size] as? NSNumber {
            byteSize = num.intValue
        } else {
            byteSize = 0
        }

        let filename = url.lastPathComponent
        let isImage = (utType?.conforms(to: .image) == true) || mime.lowercased().hasPrefix("image/")
        let isVideo = !isImage && Self.isVideo(utType: utType, mime: mime, filename: filename)
        let isArchive = !isImage && !isVideo && Self.isArchive(utType: utType, mime: mime, filename: filename)

        return InspectedFile(
            url: url,
            filename: filename,
            mime: mime,
            byteSize: byteSize,
            isImage: isImage,
            isVideo: isVideo,
            isArchive: isArchive
        )
    }

    static func isVideo(mime: String?, filename: String?) -> Bool {
        let ext = filename.map { URL(fileURLWithPath: $0).pathExtension } ?? ""
        let utType = ext.isEmpty ? nil : UTType(filenameExtension: ext)
        return isVideo(utType: utType, mime: mime, filename: filename)
    }

    private static let safeVideoExtensions: Set<String> = [
        "mp4", "mov", "m4v", "webm", "mkv", "avi", "ts", "m2ts",
    ]

    static func isSafeOpenableFileExtension(for filename: String?) -> Bool {
        guard let filename, !filename.isEmpty else { return false }
        let ext = URL(fileURLWithPath: filename).pathExtension.lowercased()
        let allowed: Set<String> = [
            "png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "tiff", "tif", "bmp",
            "mp4", "mov", "m4v", "webm", "mkv", "avi",
            "mp3", "m4a", "wav", "flac", "aac", "ogg", "opus",
            "pdf", "txt", "md", "csv", "json", "rtf",
        ]
        return allowed.contains(ext)
    }

    private static func isVideo(utType: UTType?, mime: String?, filename: String?) -> Bool {
        let ext = filename.map { URL(fileURLWithPath: $0).pathExtension.lowercased() } ?? ""
        // Prevent MIME/extension spoofing (e.g. mime="video/mp4" + filename="clip.terminal").
        if !ext.isEmpty && !safeVideoExtensions.contains(ext) {
            return false
        }
        if let mime, mime.lowercased().hasPrefix("video/") {
            return true
        }
        if let utType, utType.conforms(to: .movie) || utType.conforms(to: .video) {
            return true
        }
        return false
    }

    static func isArchive(mime: String?, filename: String?) -> Bool {
        let ext = filename.map { URL(fileURLWithPath: $0).pathExtension } ?? ""
        let utType = ext.isEmpty ? nil : UTType(filenameExtension: ext)
        return isArchive(utType: utType, mime: mime, filename: filename)
    }

    private static func isArchive(utType: UTType?, mime: String?, filename: String?) -> Bool {
        if let utType, utType.conforms(to: .archive) || utType.conforms(to: .zip) || utType.conforms(to: .gzip) {
            return true
        }
        if let mime, archiveMIMEs.contains(mime.lowercased()) {
            return true
        }
        if let filename {
            let ext = URL(fileURLWithPath: filename).pathExtension.lowercased()
            if archiveExtensions.contains(ext) {
                return true
            }
        }
        return false
    }

    static func extractVideoMetadata(from url: URL) async -> VideoMetadata {
        let asset = AVURLAsset(url: url)

        var durationSeconds: Double?
        if let cmDuration = try? await asset.load(.duration) {
            let secs = CMTimeGetSeconds(cmDuration)
            if secs.isFinite && secs > 0 {
                durationSeconds = secs
            }
        }

        var width: Int?
        var height: Int?
        if let tracks = try? await asset.loadTracks(withMediaType: .video),
           let track = tracks.first,
           let natural = try? await track.load(.naturalSize),
           let transform = try? await track.load(.preferredTransform) {
            let transformed = natural.applying(transform)
            let w = Int(abs(transformed.width).rounded())
            let h = Int(abs(transformed.height).rounded())
            if w > 0, h > 0 {
                width = w
                height = h
            }
        }

        let thumbnailBase64 = generateCompactThumbnailBase64(for: asset, duration: durationSeconds)
        return VideoMetadata(
            duration: durationSeconds,
            width: width,
            height: height,
            thumbnailBase64: thumbnailBase64
        )
    }

    private static func generateCompactThumbnailBase64(for asset: AVURLAsset, duration: Double?) -> String? {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)

        let targetSeconds: Double
        if let duration, duration > 0.2 {
            targetSeconds = min(1.0, duration * 0.1)
        } else {
            targetSeconds = 0
        }
        let targetTime = CMTime(seconds: targetSeconds, preferredTimescale: 600)

        let cgImage: CGImage?
        if let img = try? generator.copyCGImage(at: targetTime, actualTime: nil) {
            cgImage = img
        } else if targetSeconds > 0, let fallback = try? generator.copyCGImage(at: .zero, actualTime: nil) {
            cgImage = fallback
        } else {
            cgImage = nil
        }

        guard let cgImage else { return nil }
        return encodeCompactJPEG(cgImage)?.base64EncodedString()
    }

    static func encodeCompactJPEG(_ cgImage: CGImage, maxBytes: Int = maxThumbnailBytes) -> Data? {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        for quality in [0.65, 0.5, 0.35, 0.2] {
            if let data = rep.representation(using: .jpeg, properties: [.compressionFactor: quality]),
               data.count <= maxBytes {
                return data
            }
        }
        return nil
    }

    static func formatDuration(_ seconds: Double?) -> String? {
        guard let seconds, seconds.isFinite, seconds > 0 else { return nil }
        let total = max(1, Int(seconds.rounded()))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, secs)
        }
        return String(format: "%d:%02d", minutes, secs)
    }

    static func thumbnailImage(fromBase64 base64: String?) -> NSImage? {
        guard let base64, !base64.isEmpty,
              base64.utf8.count <= (maxThumbnailBytes * 4 / 3) + 16,
              let data = Data(base64Encoded: base64),
              data.count <= maxThumbnailBytes
        else { return nil }
        guard let cg = HistoryStorage.orientedCGImage(from: data, maxPixelSize: 320) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }

    static func fileIcon(path: String?, filename: String?, mime: String?) -> NSImage? {
        if let path, !path.isEmpty, FileManager.default.fileExists(atPath: path) {
            return NSWorkspace.shared.icon(forFile: path)
        }
        if let filename {
            let ext = URL(fileURLWithPath: filename).pathExtension
            if !ext.isEmpty, let utType = UTType(filenameExtension: ext) {
                return NSWorkspace.shared.icon(for: utType)
            }
        }
        if let mime, let utType = UTType(mimeType: mime) {
            return NSWorkspace.shared.icon(for: utType)
        }
        return nil
    }

    static func sfSymbolName(mime: String?, filename: String?) -> String {
        if isVideo(mime: mime, filename: filename) {
            return "film"
        }
        if isArchive(mime: mime, filename: filename) {
            return "doc.zipper"
        }
        if mime?.lowercased() == "application/pdf"
            || filename?.lowercased().hasSuffix(".pdf") == true {
            return "doc.richtext"
        }
        return "doc.fill"
    }
}
