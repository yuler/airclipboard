import AirClipboardKit
import AVFoundation
import CoreTransferable
import Foundation
import UIKit
import UniformTypeIdentifiers

struct ClipboardSnapshot: Equatable, Sendable {
    var text: String?
    var imageData: Data?
    var imageMime: String?
    var imageWidth: Int?
    var imageHeight: Int?

    var trimmedText: String {
        (text ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isImageOnly: Bool {
        trimmedText.isEmpty && imageData != nil
    }

    var isOversized: Bool {
        if !trimmedText.isEmpty {
            return (text?.utf8.count ?? 0) > ClipClient.maxTextBytes
        }
        if let data = imageData {
            return data.count > ClipClient.maxMediaBytes
        }
        return false
    }

    var imageSummary: String {
        let size = ByteCountFormatter.string(fromByteCount: Int64(imageData?.count ?? 0), countStyle: .binary)
        if let imageWidth, let imageHeight {
            return "\(imageWidth)×\(imageHeight) · \(size)"
        }
        return size
    }
}

struct PendingBroadcast: Identifiable, Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case text(String)
        case image(data: Data, mime: String, filename: String, width: Int?, height: Int?)
        case file(data: Data, mime: String, filename: String)
        case largeFile(
            url: URL,
            mime: String,
            filename: String,
            byteSize: Int,
            duration: Double?,
            width: Int?,
            height: Int?,
            thumbnailData: Data?
        )
    }

    let id = UUID()
    let content: Content

    init(text: String) {
        self.content = .text(text)
    }

    init(content: Content) {
        self.content = content
    }
}

/// Streams a picked movie from `PhotosPicker` to a temporary file on disk without loading it into RAM.
struct VideoFileTransferable: Transferable, Sendable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { video in
            SentTransferredFile(video.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appending(path: "airclipboard-pick-\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

enum MediaEncoding {
    static let targetImageBytes = 3 * 1024 * 1024 // 3 MiB auto-compression target
    static let maxThumbnailBytes = 32 * 1024      // 32 KiB metadata thumbnail cap

    static func prepareImage(_ image: UIImage) -> (data: Data, mime: String, width: Int, height: Int)? {
        let w = Int((image.size.width * image.scale).rounded())
        let h = Int((image.size.height * image.scale).rounded())
        if let png = image.pngData(), png.count <= targetImageBytes {
            return (png, "image/png", w, h)
        }
        for quality in [0.85, 0.7, 0.5] as [CGFloat] {
            if let jpg = image.jpegData(compressionQuality: quality), jpg.count <= targetImageBytes {
                return (jpg, "image/jpeg", w, h)
            }
        }
        if let jpg = image.jpegData(compressionQuality: 0.35), jpg.count <= ClipClient.maxMediaBytes {
            return (jpg, "image/jpeg", w, h)
        }
        return nil
    }

    static func mimeType(for url: URL) -> String {
        if let utType = UTType(filenameExtension: url.pathExtension),
           let preferred = utType.preferredMIMEType {
            return preferred
        }
        return "application/octet-stream"
    }

    static func mimeType(forImageData data: Data) -> String {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47]) { return "image/png" }
        if data.starts(with: [0xFF, 0xD8, 0xFF]) { return "image/jpeg" }
        if data.starts(with: [0x47, 0x49, 0x46, 0x38]) { return "image/gif" }
        return "image/jpeg"
    }

    static func formatDuration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        if h > 0 {
            return String(format: "%d:%02d:%02d", h, m, s)
        }
        return String(format: "%d:%02d", m, s)
    }

    static func fileSymbolName(mime: String?, filename: String?) -> String {
        if mime?.lowercased().hasPrefix("video/") == true {
            return "film"
        }
        if let mime = mime?.lowercased(),
           mime.contains("zip") || mime.contains("tar") || mime.contains("gzip")
            || mime.contains("rar") || mime.contains("7z") || mime.contains("compressed") {
            return "doc.zipper"
        }
        if let filename {
            let ext = (filename as NSString).pathExtension.lowercased()
            if ["zip", "tar", "gz", "tgz", "rar", "7z", "bz2", "xz"].contains(ext) {
                return "doc.zipper"
            }
            if ["mp4", "mov", "m4v", "webm", "mkv"].contains(ext) {
                return "film"
            }
        }
        return "doc.fill"
    }

    static func thumbnailImage(fromBase64 base64: String?) -> UIImage? {
        guard let base64, !base64.isEmpty,
              let data = Data(base64Encoded: base64)
        else { return nil }
        return UIImage(data: data)
    }

    /// Extracts duration, pixel dimensions, and a ≤ 32 KiB JPEG thumbnail from a local video file.
    static func extractVideoMetadata(
        url: URL
    ) async -> (duration: Double?, width: Int?, height: Int?, thumbnailData: Data?) {
        let asset = AVURLAsset(url: url)
        var durationSec: Double?
        if let cmDuration = try? await asset.load(.duration), cmDuration.isNumeric, cmDuration.seconds > 0 {
            durationSec = cmDuration.seconds
        }

        var width: Int?
        var height: Int?
        if let track = try? await asset.loadTracks(withMediaType: .video).first,
           let naturalSize = try? await track.load(.naturalSize),
           let transform = try? await track.load(.preferredTransform) {
            let transformed = naturalSize.applying(transform)
            let w = Int(abs(transformed.width).rounded())
            let h = Int(abs(transformed.height).rounded())
            if w > 0, h > 0 {
                width = w
                height = h
            }
        }

        var thumbData: Data?
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 480, height: 480)
        let targetTime = CMTime(seconds: min(0.5, (durationSec ?? 0) * 0.1), preferredTimescale: 600)
        if let cgImage = try? await generator.image(at: targetTime).image {
            let uiImage = UIImage(cgImage: cgImage)
            for quality in [0.65, 0.45, 0.3, 0.2] as [CGFloat] {
                if let jpg = uiImage.jpegData(compressionQuality: quality), jpg.count <= maxThumbnailBytes {
                    thumbData = jpg
                    break
                }
            }
        }

        return (durationSec, width, height, thumbData)
    }
}

@MainActor
extension AppModel {
    func pushImage(_ data: Data, mime: String = "image/png", filename: String? = nil, width: Int? = nil, height: Int? = nil) async {
        await run {
            let msg = try await AirClipboardService.pushImage(data, mime: mime, filename: filename, width: width, height: height, selfOnRelayWS: isRelayWSConnected)
            reloadHistory()
            return msg
        }
    }

    func pushFile(_ data: Data, mime: String, filename: String) async {
        await run {
            let msg = try await AirClipboardService.pushFile(data, mime: mime, filename: filename, selfOnRelayWS: isRelayWSConnected)
            reloadHistory()
            return msg
        }
    }

    func pushHistoryItem(_ item: ClipboardHistoryItem) async {
        if item.kind == .file, let url = historyStore.mediaURL(for: item) {
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? item.byteSize ?? 0
            if size > ClipClient.maxMediaBytes {
                pushLargeFile(
                    fileURL: url,
                    mime: item.mime ?? "application/octet-stream",
                    filename: item.filename ?? "file.bin",
                    duration: item.duration,
                    width: item.width,
                    height: item.height,
                    thumbnailBase64: item.thumbnailBase64
                )
                return
            }
        }
        await run {
            let msg: String
            switch item.kind {
            case .text:
                msg = try await AirClipboardService.push(item.text, selfOnRelayWS: isRelayWSConnected)
            case .image:
                guard let data = historyStore.mediaData(for: item) else { throw ClipError.emptyText }
                msg = try await AirClipboardService.pushImage(
                    data,
                    mime: item.mime ?? "image/png",
                    filename: item.filename,
                    width: item.width,
                    height: item.height,
                    selfOnRelayWS: isRelayWSConnected
                )
            case .file:
                guard let data = historyStore.mediaData(for: item) else { throw ClipError.emptyText }
                msg = try await AirClipboardService.pushFile(
                    data,
                    mime: item.mime ?? "application/octet-stream",
                    filename: item.filename ?? "file.bin",
                    selfOnRelayWS: isRelayWSConnected
                )
            }
            reloadHistory()
            return msg
        }
    }

    func copyHistoryItem(_ item: ClipboardHistoryItem) {
        switch item.kind {
        case .text:
            UIPasteboard.general.string = item.text
        case .image:
            guard let data = historyStore.mediaData(for: item), let img = UIImage(data: data) else { return }
            UIPasteboard.general.image = img
        case .file:
            if let name = item.filename {
                UIPasteboard.general.string = name
            }
        }
        showLiveToast(AppLanguage.text("Copied to iPhone"))
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
