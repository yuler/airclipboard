import AppKit
import CryptoKit
import Foundation

enum HistoryItemKind: String, Codable, Equatable, Sendable {
    case text
    case image
    case file
}

enum HistoryOrigin: String, Codable, Equatable, Sendable {
    case localOnly
    case synced
}

enum HistoryFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case local
    case group

    var id: String { rawValue }
}

struct HistoryItem: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    let remoteID: String?
    let kind: HistoryItemKind
    let text: String
    let mime: String?
    let filename: String?
    let byteSize: Int?
    let width: Int?
    let height: Int?
    let duration: Double?
    let thumbnailBase64: String?
    let blobID: String?
    let lanOnly: Bool
    let directURLs: [String]?
    let batchID: String?
    let batchIndex: Int?
    let batchTotal: Int?
    let imagePath: String?
    let contentHash: String?
    let source: String
    let isLocal: Bool
    let origin: HistoryOrigin
    let queued: Bool
    let timestamp: Date

    init(
        id: UUID = UUID(),
        remoteID: String? = nil,
        kind: HistoryItemKind = .text,
        text: String = "",
        mime: String? = nil,
        filename: String? = nil,
        byteSize: Int? = nil,
        width: Int? = nil,
        height: Int? = nil,
        duration: Double? = nil,
        thumbnailBase64: String? = nil,
        blobID: String? = nil,
        lanOnly: Bool = false,
        directURLs: [String]? = nil,
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        imagePath: String? = nil,
        contentHash: String? = nil,
        source: String,
        isLocal: Bool,
        origin: HistoryOrigin? = nil,
        queued: Bool = false,
        timestamp: Date = Date()
    ) {
        self.id = id
        self.remoteID = remoteID
        self.kind = kind
        self.text = text
        self.mime = mime
        self.filename = filename
        self.byteSize = byteSize
        self.width = width
        self.height = height
        self.duration = duration
        self.thumbnailBase64 = thumbnailBase64
        self.blobID = blobID
        self.lanOnly = lanOnly
        self.directURLs = directURLs
        self.batchID = batchID
        self.batchIndex = batchIndex
        self.batchTotal = batchTotal
        self.imagePath = imagePath
        self.contentHash = contentHash ?? (kind == .text && !text.isEmpty ? Self.sha256Hex(Data(text.utf8)) : nil)
        self.source = source
        self.isLocal = isLocal
        self.origin = origin ?? (remoteID != nil ? .synced : .localOnly)
        self.queued = queued
        self.timestamp = timestamp
    }

    enum CodingKeys: String, CodingKey {
        case id, remoteID, kind, text, mime, filename, byteSize, width, height
        case duration, thumbnailBase64, blobID, lanOnly, directURLs, batchID, batchIndex, batchTotal
        case imagePath, contentHash, source, isLocal, origin, queued, timestamp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.remoteID = try c.decodeIfPresent(String.self, forKey: .remoteID)
        let decodedKind = try c.decodeIfPresent(HistoryItemKind.self, forKey: .kind) ?? .text
        self.kind = decodedKind
        let decodedText = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        self.text = decodedText
        self.mime = try c.decodeIfPresent(String.self, forKey: .mime)
        self.filename = try c.decodeIfPresent(String.self, forKey: .filename)
        self.byteSize = try c.decodeIfPresent(Int.self, forKey: .byteSize)
        self.width = try c.decodeIfPresent(Int.self, forKey: .width)
        self.height = try c.decodeIfPresent(Int.self, forKey: .height)
        self.duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        self.thumbnailBase64 = try c.decodeIfPresent(String.self, forKey: .thumbnailBase64)
        self.blobID = try c.decodeIfPresent(String.self, forKey: .blobID)
        self.lanOnly = try c.decodeIfPresent(Bool.self, forKey: .lanOnly) ?? false
        self.directURLs = try c.decodeIfPresent([String].self, forKey: .directURLs)
        self.batchID = try c.decodeIfPresent(String.self, forKey: .batchID)
        self.batchIndex = try c.decodeIfPresent(Int.self, forKey: .batchIndex)
        self.batchTotal = try c.decodeIfPresent(Int.self, forKey: .batchTotal)
        self.imagePath = try c.decodeIfPresent(String.self, forKey: .imagePath)
        self.contentHash = try c.decodeIfPresent(String.self, forKey: .contentHash)
            ?? (decodedKind == .text && !decodedText.isEmpty ? Self.sha256Hex(Data(decodedText.utf8)) : nil)
        self.source = try c.decodeIfPresent(String.self, forKey: .source) ?? "Mac"
        self.isLocal = try c.decodeIfPresent(Bool.self, forKey: .isLocal) ?? true
        self.origin = try c.decodeIfPresent(HistoryOrigin.self, forKey: .origin)
            ?? (self.remoteID != nil ? .synced : .localOnly)
        self.queued = try c.decodeIfPresent(Bool.self, forKey: .queued) ?? false
        self.timestamp = try c.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
    }

    var isSynced: Bool { origin == .synced }
    var isImage: Bool { kind == .image }
    var isFile: Bool { kind == .file }
    var isVideo: Bool { isFile && FileMetadataHelper.isVideo(mime: mime, filename: filename) }
    var isArchive: Bool { isFile && FileMetadataHelper.isArchive(mime: mime, filename: filename) }
    var isURL: Bool {
        guard kind == .text else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return false }
        let lower = trimmed.lowercased()
        return lower.hasPrefix("http://") || lower.hasPrefix("https://")
    }
    var isOversizedForBroadcast: Bool { (byteSize ?? 0) > FileMetadataHelper.maxLANFileBytes }
    var isLANOnly: Bool { lanOnly || (byteSize ?? 0) > FileMetadataHelper.maxInlineMediaBytes }

    var sourceFileMissing: Bool {
        guard !isSynced, isFile else { return false }
        guard let path = imagePath, !path.isEmpty else { return true }
        return !FileManager.default.fileExists(atPath: path)
    }

    var needsLANDownload: Bool {
        guard isSynced, isFile, lanOnly else { return false }
        guard let path = imagePath, !path.isEmpty else { return true }
        return !FileManager.default.fileExists(atPath: path)
    }

    var canBroadcast: Bool {
        guard isFile else { return true }
        return !isOversizedForBroadcast && !sourceFileMissing && !needsLANDownload
    }

    var formattedDuration: String? {
        FileMetadataHelper.formatDuration(duration)
    }

    var dimensionsLabel: String? {
        guard let w = width, let h = height, w > 0, h > 0 else { return nil }
        return "\(w)×\(h)"
    }

    var formattedByteSize: String? {
        guard let byteSize, byteSize > 0 else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(byteSize), countStyle: .file)
    }

    var mediaSummary: String {
        if isImage {
            return MediaFormatters.imageSummary(mime: mime, width: width, height: height, byteSize: byteSize)
        }
        if isFile {
            let name = (filename?.isEmpty == false) ? filename! : String(localized: "File")
            if let size = MediaFormatters.formattedByteSize(byteSize) {
                return "\(name) · \(size)"
            }
            return name
        }
        return text
    }

    var summaryTitle: String {
        switch kind {
        case .text:
            return text
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .image:
            if let filename, !filename.isEmpty {
                return filename
            }
            if let dim = dimensionsLabel {
                return String(localized: "Image (\(dim))")
            }
            return String(localized: "Image")
        case .file:
            if let filename, !filename.isEmpty {
                return filename
            }
            return String(localized: "File")
        }
    }

    var metadataSummary: String {
        var parts: [String] = []
        if let dur = formattedDuration { parts.append(dur) }
        if let dim = dimensionsLabel { parts.append(dim) }
        if let size = formattedByteSize { parts.append(size) }
        if kind == .text {
            parts.append(String(localized: "\(text.count) chars"))
        }
        return parts.joined(separator: " · ")
    }

    static func sha256Hex(_ data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
