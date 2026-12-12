import Foundation

/// Every failure AirClipboardKit reports. UI layers map these to localized text.
public enum ClipError: Error, Equatable, Sendable {
    case invalidPairingURI
    case invalidMasterSecret
    case notPaired
    case emptyText
    case tooLarge(bytes: Int)
    case unsupportedVersion
    case decryptFailed
    case timeout
    case relayUnauthorized
    case relayStatus(Int)
    case network(String)
    case keychain(Int32)
}

/// A parsed `airclipboard://pair` URI (PROTOCOL.md §3.1).
public struct PairingURI: Equatable, Sendable {
    public var masterSecret: Data
    public var relayURL: URL
    public var relayToken: String?
    public var directEndpoints: [URL]

    public init(_ raw: String) throws(ClipError) {
        guard let c = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              c.scheme?.lowercased() == "airclipboard", c.host?.lowercased() == "pair"
        else { throw .invalidPairingURI }
        let items = c.queryItems ?? []
        func first(_ name: String) -> String? {
            items.first { $0.name == name }?.value.flatMap { $0.isEmpty ? nil : $0 }
        }
        guard first("v") == "1" else { throw .unsupportedVersion }
        guard let s = first("s"), let secret = Base64URL.decode(s), secret.count == 32 else {
            throw .invalidMasterSecret
        }
        guard let r = first("r"), let relay = Self.httpURL(r) else { throw .invalidPairingURI }
        masterSecret = secret
        relayURL = relay
        relayToken = first("t")
        directEndpoints = items.filter { $0.name == "d" }.compactMap { $0.value.flatMap(Self.httpURL) }
    }

    static func httpURL(_ s: String) -> URL? {
        let trimmed = s.hasSuffix("/") ? String(s.dropLast()) : s
        guard let u = URL(string: trimmed), let scheme = u.scheme?.lowercased(),
              scheme == "http" || scheme == "https", u.host?.isEmpty == false
        else { return nil }
        return u
    }
}

/// What a paired phone keeps in the Keychain (IOS.md "Secret storage").
public struct Pairing: Codable, Equatable, Sendable {
    public var masterSecret: Data
    public var relayURL: URL
    public var relayToken: String?
    public var senderID: String
    public var deviceName: String
    public var directHints: [URL]

    public init(uri: PairingURI, deviceName: String, senderID: String = Pairing.newSenderID()) {
        masterSecret = uri.masterSecret
        relayURL = uri.relayURL
        relayToken = uri.relayToken
        self.senderID = senderID
        self.deviceName = deviceName
        directHints = uri.directEndpoints
    }

    public func keys() throws(ClipError) -> ChannelKeys {
        try ChannelKeys(masterSecret: masterSecret)
    }

    public static func newSenderID() -> String {
        var bytes = [UInt8](repeating: 0, count: 8)
        for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255) }
        return Base64URL.encode(Data(bytes))
    }
}

/// Classifies a Direct Endpoint for display: Tailscale CGNAT / MagicDNS vs everything else.
public enum DirectKind: String, Sendable, Codable {
    case lan, tailscale

    public init(_ url: URL) {
        let host = url.host?.lowercased() ?? ""
        if host.hasSuffix(".ts.net") {
            self = .tailscale
            return
        }
        let octets = host.split(separator: ".").compactMap { UInt8($0) }
        // 100.64.0.0/10
        self = octets.count == 4 && octets[0] == 100 && (64...127).contains(octets[1]) ? .tailscale : .lan
    }
}
