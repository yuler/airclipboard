import Foundation
import Security

/// The App Group shared by the host app, Share Extension, and Control Center widget.
public enum AppGroup {
    public static let id = "group.dev.yuler.airclipboard"
}

/// Keeps the Pairing in the Keychain, this device only, shared through the App Group access group.
public struct PairingStore: Sendable {
    let service = "dev.yuler.airclipboard.pairing"
    let account = "main"
    let accessGroup: String?

    public init(accessGroup: String? = AppGroup.id) {
        self.accessGroup = accessGroup
    }

    private func baseQuery() -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    public func load() throws(ClipError) -> Pairing? {
        var q = baseQuery()
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw .keychain(status) }
        return try? JSONDecoder().decode(Pairing.self, from: data)
    }

    public func save(_ pairing: Pairing) throws(ClipError) {
        guard let data = try? JSONEncoder().encode(pairing) else { throw .keychain(errSecParam) }
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
        ]
        var status = SecItemUpdate(baseQuery() as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(baseQuery().merging(attrs) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw .keychain(status) }
    }

    /// Leave: delete the local Master Secret.
    public func delete() throws(ClipError) {
        let status = SecItemDelete(baseQuery() as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status) }
    }
}

/// Direct Endpoint addresses found by the host app's mDNS browse. Not secret, so App Group defaults.
public struct EndpointCache: Sendable {
    let key = "directEndpointCache"
    let suite: String?

    public init(suite: String? = AppGroup.id) {
        self.suite = suite
    }

    private var defaults: UserDefaults { suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard }

    public func load() -> [URL] {
        (defaults.stringArray(forKey: key) ?? []).compactMap(URL.init(string:))
    }

    public func save(_ urls: [URL]) {
        defaults.set(urls.map(\.absoluteString), forKey: key)
    }

    public func clear() {
        defaults.removeObject(forKey: key)
    }

    /// Pairing URI hints first, then cached browse results, without duplicates.
    public func candidates(for pairing: Pairing) -> [URL] {
        var seen = Set<String>()
        return (pairing.directHints + load()).filter { seen.insert($0.absoluteString).inserted }
    }
}
