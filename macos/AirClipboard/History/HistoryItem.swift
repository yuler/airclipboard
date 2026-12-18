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
    let imagePath: String?
    let contentHash: String?
    let source: String
    let isLocal: Bool
    let origin: HistoryOrigin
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
        imagePath: String? = nil,
        contentHash: String? = nil,
        source: String,
        isLocal: Bool,
        origin: HistoryOrigin? = nil,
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
        self.imagePath = imagePath
        self.contentHash = contentHash ?? (kind == .text && !text.isEmpty ? Self.sha256Hex(Data(text.utf8)) : nil)
        self.source = source
        self.isLocal = isLocal
        self.origin = origin ?? (remoteID != nil ? .synced : .localOnly)
        self.timestamp = timestamp
    }

    enum CodingKeys: String, CodingKey {
        case id, remoteID, kind, text, mime, filename, byteSize, width, height
        case imagePath, contentHash, source, isLocal, origin, timestamp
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
        self.imagePath = try c.decodeIfPresent(String.self, forKey: .imagePath)
        self.contentHash = try c.decodeIfPresent(String.self, forKey: .contentHash)
            ?? (decodedKind == .text && !decodedText.isEmpty ? Self.sha256Hex(Data(decodedText.utf8)) : nil)
        self.source = try c.decodeIfPresent(String.self, forKey: .source) ?? "Mac"
        self.isLocal = try c.decodeIfPresent(Bool.self, forKey: .isLocal) ?? true
        self.origin = try c.decodeIfPresent(HistoryOrigin.self, forKey: .origin)
            ?? (self.remoteID != nil ? .synced : .localOnly)
        self.timestamp = try c.decodeIfPresent(Date.self, forKey: .timestamp) ?? Date()
    }

    var isSynced: Bool { origin == .synced }
    var isImage: Bool { kind == .image }
    var isFile: Bool { kind == .file }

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
