import CryptoKit
import Foundation

/// Base64url without padding (RFC 4648 §5), the only binary encoding on the wire.
public enum Base64URL {
    public static func encode(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func decode(_ string: String) -> Data? {
        guard string.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }) else {
            return nil
        }
        var s = string.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem == 1 { return nil }
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: s)
    }
}

/// The routing identifier and AES-256-GCM key of one Channel (main or Guest).
public struct ChannelKeys: Sendable {
    public static let channelInfo = "airclipboard-channel-v1"
    public static let encKeyInfo = "airclipboard-aes256gcm-v1"

    public let channelID: String
    public let encKey: SymmetricKey

    /// Main Channel keys derived from a 32-byte Master Secret (PROTOCOL.md §2.1).
    public init(masterSecret: Data) throws(ClipError) {
        guard masterSecret.count == 32 else { throw .invalidMasterSecret }
        let ikm = SymmetricKey(data: masterSecret)
        func derive(_ info: String) -> SymmetricKey {
            HKDF<SHA256>.deriveKey(inputKeyMaterial: ikm, salt: Data(), info: Data(info.utf8), outputByteCount: 32)
        }
        channelID = Base64URL.encode(derive(Self.channelInfo).withUnsafeBytes { Data($0) })
        encKey = derive(Self.encKeyInfo)
    }

    /// Guest Channel keys: the raw guest key is the AES key (PROTOCOL.md §2.2).
    public init(guestChannel: String, guestKey: Data) {
        channelID = guestChannel
        encKey = SymmetricKey(data: guestKey)
    }

    var aad: Data { Data("v1:\(channelID)".utf8) }
}

/// Payload kind inside a decrypted `ClipboardPayload`.
public enum ClipboardPayloadKind: String, Codable, Sendable, Equatable {
    case text
    case image
    case file
}

/// The decrypted body of a Wire Envelope (PROTOCOL.md §2.3).
public struct ClipboardPayload: Codable, Sendable, Equatable {
    public var op: String?
    public var kind: String?
    public var text: String
    public var mime: String?
    public var filename: String?
    public var data: String?
    public var byteSize: Int?
    public var width: Int?
    public var height: Int?
    public var duration: Double?
    public var thumbnail: String?
    public var blobID: String?
    public var lanOnly: Bool?
    public var directURLs: [String]?
    public var batchID: String?
    public var batchIndex: Int?
    public var batchTotal: Int?
    public var targetID: String?
    public var sender: String
    public var ts: Int64

    enum CodingKeys: String, CodingKey {
        case op, kind, text, mime, filename, data, width, height, duration, thumbnail, sender, ts
        case byteSize = "byte_size"
        case blobID = "blob_id"
        case lanOnly = "lan_only"
        case directURLs = "direct_urls"
        case batchID = "batch_id"
        case batchIndex = "batch_index"
        case batchTotal = "batch_total"
        case targetID = "target_id"
    }

    public var effectiveKind: ClipboardPayloadKind {
        ClipboardPayloadKind(rawValue: kind ?? "") ?? .text
    }

    public var isLANBlob: Bool {
        lanOnly == true && !(blobID?.isEmpty ?? true)
    }

    public func decodedMediaData() -> Data? {
        guard let data, !data.isEmpty else { return nil }
        let raw = Data(base64Encoded: data) ?? Base64URL.decode(data)
        guard let raw, !raw.isEmpty, raw.count <= ClipClient.maxMediaBytes else { return nil }
        return raw
    }

    public init(
        op: String? = nil,
        kind: String? = nil,
        text: String = "",
        mime: String? = nil,
        filename: String? = nil,
        data: String? = nil,
        byteSize: Int? = nil,
        width: Int? = nil,
        height: Int? = nil,
        duration: Double? = nil,
        thumbnail: String? = nil,
        blobID: String? = nil,
        lanOnly: Bool? = nil,
        directURLs: [String]? = nil,
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        targetID: String? = nil,
        sender: String,
        ts: Int64
    ) {
        self.op = op
        self.kind = kind
        self.text = text
        self.mime = mime
        self.filename = filename
        self.data = data
        self.byteSize = byteSize
        self.width = width
        self.height = height
        self.duration = duration
        self.thumbnail = thumbnail
        self.blobID = blobID
        self.lanOnly = lanOnly
        self.directURLs = directURLs
        self.batchID = batchID
        self.batchIndex = batchIndex
        self.batchTotal = batchTotal
        self.targetID = targetID
        self.sender = sender
        self.ts = ts
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        op = try c.decodeIfPresent(String.self, forKey: .op)
        kind = try c.decodeIfPresent(String.self, forKey: .kind)
        text = try c.decodeIfPresent(String.self, forKey: .text) ?? ""
        mime = try c.decodeIfPresent(String.self, forKey: .mime)
        filename = try c.decodeIfPresent(String.self, forKey: .filename)
        data = try c.decodeIfPresent(String.self, forKey: .data)
        byteSize = try c.decodeIfPresent(Int.self, forKey: .byteSize)
        width = try c.decodeIfPresent(Int.self, forKey: .width)
        height = try c.decodeIfPresent(Int.self, forKey: .height)
        duration = try c.decodeIfPresent(Double.self, forKey: .duration)
        thumbnail = try c.decodeIfPresent(String.self, forKey: .thumbnail)
        blobID = try c.decodeIfPresent(String.self, forKey: .blobID)
        lanOnly = try c.decodeIfPresent(Bool.self, forKey: .lanOnly)
        directURLs = try c.decodeIfPresent([String].self, forKey: .directURLs)
        batchID = try c.decodeIfPresent(String.self, forKey: .batchID)
        batchIndex = try c.decodeIfPresent(Int.self, forKey: .batchIndex)
        batchTotal = try c.decodeIfPresent(Int.self, forKey: .batchTotal)
        targetID = try c.decodeIfPresent(String.self, forKey: .targetID)
        sender = try c.decodeIfPresent(String.self, forKey: .sender) ?? ""
        ts = try c.decodeIfPresent(Int64.self, forKey: .ts) ?? 0
    }
}

/// The JSON object the Relay and Direct Endpoints carry (PROTOCOL.md §2.4).
public struct WireEnvelope: Codable, Sendable, Equatable {
    public var v: Int
    public var id: String
    public var senderID: String
    public var nonce: String
    public var ciphertext: String

    enum CodingKeys: String, CodingKey {
        case v, id, nonce, ciphertext
        case senderID = "sender_id"
    }

    public init(v: Int = 1, id: String, senderID: String, nonce: String, ciphertext: String) {
        self.v = v
        self.id = id
        self.senderID = senderID
        self.nonce = nonce
        self.ciphertext = ciphertext
    }

    /// Encrypts raw plaintext bytes. `nonce` is fixed only by test vectors.
    public static func seal(
        plaintext: Data, keys: ChannelKeys, senderID: String,
        id: String = UUID().uuidString.lowercased(), nonce: AES.GCM.Nonce = AES.GCM.Nonce()
    ) throws -> WireEnvelope {
        let box = try AES.GCM.seal(plaintext, using: keys.encKey, nonce: nonce, authenticating: keys.aad)
        return WireEnvelope(
            id: id, senderID: senderID,
            nonce: Base64URL.encode(Data(nonce)),
            ciphertext: Base64URL.encode(box.ciphertext + box.tag)
        )
    }

    public static func seal(_ payload: ClipboardPayload, keys: ChannelKeys, senderID: String) throws -> WireEnvelope {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.withoutEscapingSlashes]
        return try seal(plaintext: encoder.encode(payload), keys: keys, senderID: senderID)
    }

    public func openPlaintext(keys: ChannelKeys) throws(ClipError) -> Data {
        guard v == 1 else { throw .unsupportedVersion }
        guard let n = Base64URL.decode(nonce), n.count == 12,
              let ct = Base64URL.decode(ciphertext), ct.count >= 16,
              let gcmNonce = try? AES.GCM.Nonce(data: n),
              let box = try? AES.GCM.SealedBox(nonce: gcmNonce, ciphertext: ct.dropLast(16), tag: ct.suffix(16)),
              let plain = try? AES.GCM.open(box, using: keys.encKey, authenticating: keys.aad)
        else { throw .decryptFailed }
        return plain
    }

    public func open(keys: ChannelKeys) throws(ClipError) -> ClipboardPayload {
        let plain = try openPlaintext(keys: keys)
        guard let payload = try? JSONDecoder().decode(ClipboardPayload.self, from: plain) else {
            throw .decryptFailed
        }
        return payload
    }
}
