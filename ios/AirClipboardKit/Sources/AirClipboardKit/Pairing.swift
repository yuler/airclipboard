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
    case lanRequired
}

/// A parsed `airclipboard://pair` URI (PROTOCOL.md §3.1).
public struct PairingURI: Equatable, Sendable {
    public var masterSecret: Data
    public var relayURL: URL
    public var relayToken: String?
    public var directEndpoints: [URL]
    public var hostName: String?
    public var groupName: String?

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
        hostName = first("n")
        groupName = first("g")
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
public struct Pairing: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    /// Friendly label for the remote computer/channel (shown in the iPhone device switcher).
    public var name: String?
    public var masterSecret: Data
    public var relayURL: URL
    public var relayToken: String?
    public var senderID: String
    /// This iPhone's own device name (sent inside encrypted payloads).
    public var deviceName: String
    public var directHints: [URL]

    public var displayName: String {
        if let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
            return trimmed
        }
        if let host = directHints.first?.host(), !host.isEmpty {
            return host
        }
        if let host = relayURL.host(), !host.isEmpty {
            return host
        }
        return ((try? keys().channelID).map { String($0.prefix(8)) }) ?? "Device"
    }

    public var primaryAddress: String {
        directHints.first?.absoluteString ?? relayURL.absoluteString
    }

    public init(
        uri: PairingURI,
        deviceName: String,
        senderID: String = Pairing.newSenderID(),
        name: String? = nil,
        id: String? = nil
    ) {
        self.masterSecret = uri.masterSecret
        self.relayURL = uri.relayURL
        self.relayToken = uri.relayToken
        self.senderID = senderID
        self.deviceName = deviceName
        self.directHints = uri.directEndpoints
        let trimmedName = name?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = (trimmedName?.isEmpty == false) ? trimmedName : (uri.groupName ?? uri.hostName)
        let derivedID = (try? ChannelKeys(masterSecret: uri.masterSecret).channelID)
        self.id = id ?? derivedID ?? UUID().uuidString
    }

    enum CodingKeys: String, CodingKey {
        case id, name, masterSecret, relayURL, relayToken, senderID, deviceName, directHints
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        masterSecret = try c.decode(Data.self, forKey: .masterSecret)
        relayURL = try c.decode(URL.self, forKey: .relayURL)
        relayToken = try c.decodeIfPresent(String.self, forKey: .relayToken)
        senderID = try c.decode(String.self, forKey: .senderID)
        deviceName = try c.decode(String.self, forKey: .deviceName)
        directHints = try c.decodeIfPresent([URL].self, forKey: .directHints) ?? []
        name = try c.decodeIfPresent(String.self, forKey: .name)
        let decodedID = try c.decodeIfPresent(String.self, forKey: .id)
        let derivedID = (try? ChannelKeys(masterSecret: masterSecret).channelID)
        id = decodedID ?? derivedID ?? UUID().uuidString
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

/// Multi-device pairing registry persisted in Keychain, with one active target at a time.
public struct PairingRegistry: Codable, Equatable, Sendable {
    public var items: [Pairing]
    public var activeID: String?

    public init(items: [Pairing] = [], activeID: String? = nil) {
        self.items = items
        self.activeID = activeID
    }

    public var active: Pairing? {
        if let activeID, let match = items.first(where: { $0.id == activeID }) {
            return match
        }
        return items.first
    }

    public func containsChannel(for uri: PairingURI) -> Bool {
        guard let chID = try? ChannelKeys(masterSecret: uri.masterSecret).channelID else { return false }
        return items.contains { (try? $0.keys().channelID) == chID || $0.id == chID }
    }

    public mutating func upsert(_ incoming: Pairing) {
        let incomingChannel = try? incoming.keys().channelID
        if let idx = items.firstIndex(where: {
            $0.id == incoming.id || (incomingChannel != nil && (try? $0.keys().channelID) == incomingChannel)
        }) {
            var merged = incoming
            if merged.name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true {
                merged.name = items[idx].name
            }
            items[idx] = merged
            activeID = merged.id
        } else {
            items.append(incoming)
            activeID = incoming.id
        }
    }

    public mutating func select(id: String) {
        guard items.contains(where: { $0.id == id }) else { return }
        activeID = id
    }

    public mutating func rename(id: String, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let idx = items.firstIndex(where: { $0.id == id }) else { return }
        items[idx].name = trimmed.isEmpty ? nil : trimmed
    }

    public mutating func remove(id: String) {
        items.removeAll { $0.id == id }
        if activeID == id {
            activeID = items.first?.id
        }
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
