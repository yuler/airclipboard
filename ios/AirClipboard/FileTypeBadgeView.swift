import AirClipboardKit
import AVFoundation
import SwiftUI
import UIKit

enum FileVisualKind: Equatable {
    case video
    case audio
    case pdf
    case word
    case excel
    case powerpoint
    case archive
    case code
    case text
    case image
    case generic
}

struct FileVisualStyle {
    let kind: FileVisualKind
    let symbolName: String
    let tint: Color
    let badgeText: String?

    static func resolve(mime: String?, filename: String?) -> FileVisualStyle {
        let lowerMime = mime?.lowercased() ?? ""
        let rawExt = filename.map { ($0 as NSString).pathExtension.lowercased() } ?? ""
        let ext = rawExt.filter { $0.isASCII && ($0.isLetter || $0.isNumber) }

        let kind = classify(lowerMime: lowerMime, ext: ext)
        let badge = badgeLabel(ext: ext, lowerMime: lowerMime, kind: kind)

        switch kind {
        case .video:
            return FileVisualStyle(kind: .video, symbolName: "film.fill", tint: .purple, badgeText: badge)
        case .audio:
            return FileVisualStyle(kind: .audio, symbolName: "music.note", tint: .pink, badgeText: badge)
        case .pdf:
            return FileVisualStyle(kind: .pdf, symbolName: "doc.richtext.fill", tint: .red, badgeText: badge ?? "PDF")
        case .word:
            return FileVisualStyle(kind: .word, symbolName: "doc.text.fill", tint: .blue, badgeText: badge ?? "DOC")
        case .excel:
            return FileVisualStyle(kind: .excel, symbolName: "tablecells.fill", tint: .green, badgeText: badge ?? "XLS")
        case .powerpoint:
            return FileVisualStyle(kind: .powerpoint, symbolName: "play.rectangle.fill", tint: .orange, badgeText: badge ?? "PPT")
        case .archive:
            return FileVisualStyle(kind: .archive, symbolName: "doc.zipper", tint: .brown, badgeText: badge ?? "ZIP")
        case .code:
            return FileVisualStyle(kind: .code, symbolName: "chevron.left.forwardslash.chevron.right", tint: .teal, badgeText: badge)
        case .text:
            return FileVisualStyle(kind: .text, symbolName: "doc.plaintext.fill", tint: .cyan, badgeText: badge ?? "TXT")
        case .image:
            return FileVisualStyle(kind: .image, symbolName: "photo.fill", tint: .indigo, badgeText: badge)
        case .generic:
            return FileVisualStyle(kind: .generic, symbolName: "doc.fill", tint: .indigo, badgeText: badge)
        }
    }

    private static func classify(lowerMime: String, ext: String) -> FileVisualKind {
        if lowerMime.hasPrefix("video/") || ["mp4", "mov", "m4v", "webm", "mkv", "avi"].contains(ext) {
            return .video
        }
        if lowerMime.hasPrefix("audio/")
            || ["mp3", "m4a", "wav", "flac", "aac", "ogg", "opus", "aiff", "wma", "caf"].contains(ext) {
            return .audio
        }
        if lowerMime == "application/pdf" || ext == "pdf" {
            return .pdf
        }
        if lowerMime.contains("wordprocessingml") || lowerMime == "application/msword"
            || ["doc", "docx", "pages", "rtf", "odt"].contains(ext) {
            return .word
        }
        if lowerMime.contains("spreadsheetml") || lowerMime == "application/vnd.ms-excel"
            || ["xls", "xlsx", "numbers", "csv", "ods"].contains(ext) {
            return .excel
        }
        if lowerMime.contains("presentationml") || lowerMime == "application/vnd.ms-powerpoint"
            || ["ppt", "pptx", "key", "odp"].contains(ext) {
            return .powerpoint
        }
        if lowerMime.contains("zip") || lowerMime.contains("tar") || lowerMime.contains("gzip")
            || lowerMime.contains("rar") || lowerMime.contains("7z") || lowerMime.contains("compressed")
            || ["zip", "tar", "gz", "tgz", "rar", "7z", "bz2", "xz", "dmg", "pkg"].contains(ext) {
            return .archive
        }
        if lowerMime.contains("json") || lowerMime.contains("javascript") || lowerMime.contains("xml")
            || ["json", "yaml", "yml", "xml", "html", "css", "js", "ts", "tsx", "jsx", "swift",
                "py", "go", "rs", "sh", "sql", "toml", "c", "cpp", "h", "java", "kt"].contains(ext) {
            return .code
        }
        if lowerMime.hasPrefix("text/") || ["txt", "md", "markdown", "log", "ini", "conf"].contains(ext) {
            return .text
        }
        if lowerMime.hasPrefix("image/") || ["png", "jpg", "jpeg", "webp", "gif", "heic", "svg"].contains(ext) {
            return .image
        }
        return .generic
    }

    private static func badgeLabel(ext: String, lowerMime: String, kind: FileVisualKind) -> String? {
        if !ext.isEmpty && ext.count <= 4 {
            return ext.uppercased()
        }
        if ext == "markdown" { return "MD" }
        if ext == "pages" { return "PAGE" }
        if ext == "numbers" { return "NUM" }
        if ext == "swift" { return "SWFT" }
        switch kind {
        case .video: return lowerMime.contains("quicktime") ? "MOV" : "VID"
        case .audio: return lowerMime.contains("mpeg") ? "MP3" : "AUD"
        case .pdf: return "PDF"
        case .word: return "DOC"
        case .excel: return "XLS"
        case .powerpoint: return "PPT"
        case .archive: return "ZIP"
        case .code: return "CODE"
        case .text: return "TXT"
        case .image: return "IMG"
        case .generic: return nil
        }
    }
}

/// Color-coded file badge with category icon and crisp extension pill.
struct FileTypeBadgeView: View {
    enum Size {
        case mini     // 21x21 (batch collage)
        case compact  // 40x40 (list row)
        case medium   // 54x54 (detail card)
        case large    // 74x74 (LAN download card)

        var dimension: CGFloat {
            switch self {
            case .mini: 21
            case .compact: 40
            case .medium: 54
            case .large: 74
            }
        }

        var cornerRadius: CGFloat {
            switch self {
            case .mini: 4
            case .compact: 10
            case .medium: 14
            case .large: 18
            }
        }

        var iconFont: Font {
            switch self {
            case .mini: .system(size: 10, weight: .semibold)
            case .compact: .system(size: 16, weight: .semibold)
            case .medium: .system(size: 22, weight: .semibold)
            case .large: .system(size: 30, weight: .semibold)
            }
        }

        var badgeFontSize: CGFloat {
            switch self {
            case .mini: 0
            case .compact: 7.5
            case .medium: 9.5
            case .large: 11
            }
        }
    }

    let mime: String?
    let filename: String?
    var size: Size = .compact

    private var style: FileVisualStyle {
        FileVisualStyle.resolve(mime: mime, filename: filename)
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [style.tint.opacity(0.20), style.tint.opacity(0.09)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
                        .strokeBorder(style.tint.opacity(0.22), lineWidth: 0.75)
                )

            if size == .mini {
                Image(systemName: style.symbolName)
                    .font(size.iconFont)
                    .foregroundStyle(style.tint)
            } else {
                VStack(spacing: size == .compact ? 2 : 4) {
                    Image(systemName: style.symbolName)
                        .font(size.iconFont)
                        .foregroundStyle(style.tint)

                    if let label = style.badgeText, size.badgeFontSize > 0 {
                        Text(label)
                            .font(.system(size: size.badgeFontSize, weight: .bold, design: .rounded))
                            .foregroundStyle(.white)
                            .padding(.horizontal, size == .compact ? 4 : 6)
                            .padding(.vertical, size == .compact ? 0.8 : 1.5)
                            .background(style.tint.opacity(0.9), in: Capsule())
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                }
            }
        }
        .frame(width: size.dimension, height: size.dimension)
    }
}

/// Caches locally extracted video first-frame thumbnails so videos received without a sender
/// thumbnail still render a crisp preview frame in the history list.
@MainActor
final class VideoThumbnailCache {
    static let shared = VideoThumbnailCache()

    private let cache = NSCache<NSString, UIImage>()

    private init() {
        cache.countLimit = 80
    }

    func cachedImage(for url: URL) -> UIImage? {
        cache.object(forKey: url.path as NSString)
    }

    func thumbnail(for url: URL) async -> UIImage? {
        let key = url.path as NSString
        if let existing = cache.object(forKey: key) {
            return existing
        }
        guard let cgImage = await Self.extractFrame(from: url) else {
            return nil
        }
        let image = UIImage(cgImage: cgImage)
        cache.setObject(image, forKey: key)
        return image
    }

    private nonisolated static func extractFrame(from url: URL) async -> CGImage? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 240, height: 240)
        let time = CMTime(seconds: 0.25, preferredTimescale: 600)
        if let result = try? await generator.image(at: time) {
            return result.image
        }
        if let fallback = try? await generator.image(at: .zero) {
            return fallback.image
        }
        return nil
    }
}

/// Renders a video thumbnail (from metadata base64 or a locally extracted frame) with a play pill,
/// falling back cleanly to `FileTypeBadgeView`.
struct VideoThumbnailBadgeView: View {
    let item: ClipboardHistoryItem
    var width: CGFloat = 44
    var height: CGFloat = 40

    @State private var localThumb: UIImage?

    private var embeddedThumb: UIImage? {
        MediaEncoding.thumbnailImage(fromBase64: item.thumbnailBase64)
    }

    private var resolvedThumb: UIImage? {
        embeddedThumb ?? localThumb
    }

    var body: some View {
        Group {
            if let thumb = resolvedThumb {
                ZStack {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(width: width, height: height)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    Image(systemName: "play.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
            } else {
                FileTypeBadgeView(mime: item.mime, filename: item.filename, size: .compact)
            }
        }
        .task(id: item.mediaFileName) {
            guard embeddedThumb == nil,
                  let url = AirClipboardService.history.mediaURL(for: item)
            else { return }
            if let cached = VideoThumbnailCache.shared.cachedImage(for: url) {
                localThumb = cached
                return
            }
            localThumb = await VideoThumbnailCache.shared.thumbnail(for: url)
        }
    }
}
