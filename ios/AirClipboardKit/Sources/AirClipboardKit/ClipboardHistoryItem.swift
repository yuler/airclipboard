import Foundation

/// Where a clipboard history entry originated.
public enum ClipboardHistorySource: String, Codable, Equatable, Sendable {
    case clipboard
    case pushed
    case pulled
    case shared
}

/// A single text, image, video, or file entry stored in the shared iOS group clipboard history.
public struct ClipboardHistoryItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var remoteID: String?
    public var kind: ClipboardPayloadKind
    public var text: String
    public var mime: String?
    public var filename: String?
    public var mediaFileName: String?
    public var byteSize: Int?
    public var width: Int?
    public var height: Int?
    public var duration: Double?
    public var thumbnailBase64: String?
    public var blobID: String?
    public var lanOnly: Bool
    public var directURLs: [String]?
    public var batchID: String?
    public var batchIndex: Int?
    public var batchTotal: Int?
    public var source: ClipboardHistorySource
    public var deviceName: String?
    public var timestamp: Date
    public var isStarred: Bool
    public var isArchived: Bool

    public var isVideo: Bool {
        let lowerMime = mime?.lowercased() ?? ""
        if lowerMime.hasPrefix("video/") {
            return true
        }
        // An explicit audio MIME wins over a video-looking extension (e.g. audio/mp4 named ".mp4").
        if lowerMime.hasPrefix("audio/") {
            return false
        }
        if let filename {
            let ext = (filename as NSString).pathExtension.lowercased()
            return ["mp4", "mov", "m4v", "webm", "mkv", "avi"].contains(ext)
        }
        return false
    }

    public var isAudio: Bool {
        let lowerMime = mime?.lowercased() ?? ""
        if lowerMime.hasPrefix("audio/") {
            return true
        }
        // An explicit video MIME wins over an audio-looking extension (e.g. video/ogg named ".ogg").
        if lowerMime.hasPrefix("video/") {
            return false
        }
        if let filename {
            let ext = (filename as NSString).pathExtension.lowercased()
            return ["mp3", "m4a", "wav", "flac", "aac", "ogg", "opus", "aiff", "wma", "caf"].contains(ext)
        }
        return false
    }

    public var needsDownload: Bool {
        lanOnly && blobID != nil && mediaFileName == nil
    }

    public var isArchive: Bool {
        if let mime = mime?.lowercased() {
            if mime.contains("zip") || mime.contains("tar") || mime.contains("gzip")
                || mime.contains("rar") || mime.contains("7z") || mime.contains("compressed") {
                return true
            }
        }
        if let filename {
            let ext = (filename as NSString).pathExtension.lowercased()
            return ["zip", "tar", "gz", "tgz", "rar", "7z", "bz2", "xz"].contains(ext)
        }
        return false
    }

    public var directEndpointURLs: [URL] {
        (directURLs ?? [])
            .compactMap(URL.init(string:))
            .filter(EndpointValidation.isAllowedDirectEndpointURL)
    }

    public init(
        id: UUID = UUID(),
        remoteID: String? = nil,
        kind: ClipboardPayloadKind = .text,
        text: String,
        mime: String? = nil,
        filename: String? = nil,
        mediaFileName: String? = nil,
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
        source: ClipboardHistorySource,
        deviceName: String? = nil,
        timestamp: Date = .now,
        isStarred: Bool = false,
        isArchived: Bool = false
    ) {
        self.id = id
        self.remoteID = remoteID
        self.kind = kind
        self.text = text
        self.mime = mime
        self.filename = filename
        self.mediaFileName = mediaFileName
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
        self.source = source
        self.deviceName = deviceName
        self.timestamp = timestamp
        self.isStarred = isStarred
        self.isArchived = isArchived
    }

    enum CodingKeys: String, CodingKey {
        case id, remoteID, kind, text, mime, filename, mediaFileName, byteSize, width, height
        case duration, thumbnailBase64, blobID, lanOnly, directURLs, batchID, batchIndex, batchTotal
        case source, deviceName, timestamp, isStarred, isArchived
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        remoteID = try c.decodeIfPresent(String.self, forKey: .remoteID)
        kind = try c.decodeIfPresent(ClipboardPayloadKind.self, forKey: .kind) ?? .text
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        mime = try c.decodeIfPresent(String.self, forKey: .mime)
        filename = try c.decodeIfPresent(String.self, forKey: .filename)
        mediaFileName = try c.decodeIfPresent(String.self, forKey: .mediaFileName)
        byteSize = try c.decodeIfPresent(Int.self, forKey: .byteSize)
        width = try c.decodeIfPresent(Int.self, forKey: .width)
        height = try c.decodeIfPresent(Int.self, forKey: .height)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        thumbnailBase64 = try c.decodeIfPresent(String.self, forKey: .thumbnailBase64)
        blobID = try c.decodeIfPresent(String.self, forKey: .blobID)
        lanOnly = try c.decodeIfPresent(Bool.self, forKey: .lanOnly) ?? false
        directURLs = try c.decodeIfPresent([String].self, forKey: .directURLs)
        batchID = try c.decodeIfPresent(String.self, forKey: .batchID)
        batchIndex = try c.decodeIfPresent(Int.self, forKey: .batchIndex)
        batchTotal = try c.decodeIfPresent(Int.self, forKey: .batchTotal)
        source = try c.decode(ClipboardHistorySource.self, forKey: .source)
        deviceName = try c.decodeIfPresent(String.self, forKey: .deviceName)
        timestamp = try c.decode(Date.self, forKey: .timestamp)
        isStarred = try c.decodeIfPresent(Bool.self, forKey: .isStarred) ?? false
        isArchived = try c.decodeIfPresent(Bool.self, forKey: .isArchived) ?? false
    }
}
