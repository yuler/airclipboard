import AirClipboardKit
import Foundation
import UIKit
import UniformTypeIdentifiers

struct ClipboardSnapshot: Equatable, Sendable {
    var text: String?
    var imageData: Data?
    var imageMime: String?
    var imageWidth: Int?
    var imageHeight: Int?
    var hasImage: Bool
    var hasURL: Bool

    var trimmedText: String {
        (text ?? "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isImageOnly: Bool {
        trimmedText.isEmpty && imageData != nil
    }

    var isEmpty: Bool {
        trimmedText.isEmpty && !hasImage && imageData == nil
    }

    var charCount: Int { text?.count ?? 0 }

    var byteCount: Int {
        if !trimmedText.isEmpty {
            return text?.utf8.count ?? 0
        }
        return imageData?.count ?? 0
    }

    var isOversized: Bool {
        if !trimmedText.isEmpty {
            return byteCount > ClipClient.maxTextBytes
        }
        if let data = imageData {
            return data.count > ClipClient.maxMediaBytes
        }
        return false
    }

    var kindLabel: String {
        if isImageOnly || (hasImage && trimmedText.isEmpty) { return String(localized: "Image") }
        if hasURL { return String(localized: "URL") }
        return String(localized: "Text")
    }

    var metaSummary: String {
        if isImageOnly {
            let formatted = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .binary)
            if let w = imageWidth, let h = imageHeight, w > 0, h > 0 {
                return "\(w)×\(h) · \(formatted)"
            }
            return formatted
        }
        return "\(kindLabel) · \(charCount) chars"
    }
}

struct PendingBroadcast: Identifiable, Equatable, Sendable {
    enum Content: Equatable, Sendable {
        case text(String)
        case image(data: Data, mime: String, filename: String, width: Int?, height: Int?)
        case file(data: Data, mime: String, filename: String)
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

enum MediaEncoding {
    static let targetImageBytes = 3 * 1024 * 1024 // 3 MiB auto-compression target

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
}

@MainActor
extension AppModel {
    func pushImage(_ data: Data, mime: String = "image/png", filename: String? = nil, width: Int? = nil, height: Int? = nil) async {
        await run {
            let msg = try await AirClipboardService.pushImage(data, mime: mime, filename: filename, width: width, height: height)
            reloadHistory()
            return msg
        }
    }

    func pushFile(_ data: Data, mime: String, filename: String) async {
        await run {
            let msg = try await AirClipboardService.pushFile(data, mime: mime, filename: filename)
            reloadHistory()
            return msg
        }
    }

    func pushClipboardSnapshot() async {
        guard let snapshot = clipboardSnapshot, !snapshot.isEmpty else {
            reportEmptyClipboard()
            return
        }
        if !snapshot.trimmedText.isEmpty {
            await push(snapshot.trimmedText)
        } else if let data = snapshot.imageData {
            let mime = snapshot.imageMime ?? "image/png"
            let ext = mime == "image/png" ? "png" : "jpg"
            await pushImage(data, mime: mime, filename: "Clipboard.\(ext)", width: snapshot.imageWidth, height: snapshot.imageHeight)
        } else {
            reportEmptyClipboard()
        }
    }

    func pushHistoryItem(_ item: ClipboardHistoryItem) async {
        await run {
            let msg: String
            switch item.kind {
            case .text:
                msg = try await AirClipboardService.push(item.text)
            case .image:
                guard let data = historyStore.mediaData(for: item) else { throw ClipError.emptyText }
                msg = try await AirClipboardService.pushImage(
                    data,
                    mime: item.mime ?? "image/png",
                    filename: item.filename,
                    width: item.width,
                    height: item.height
                )
            case .file:
                guard let data = historyStore.mediaData(for: item) else { throw ClipError.emptyText }
                msg = try await AirClipboardService.pushFile(
                    data,
                    mime: item.mime ?? "application/octet-stream",
                    filename: item.filename ?? "file.bin"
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
        setLastResult(String(localized: "Copied to iPhone"))
        showLiveToast(String(localized: "Copied to iPhone"))
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
