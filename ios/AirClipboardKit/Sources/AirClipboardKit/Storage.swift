import Foundation
import Security

/// The App Group shared by the host app, Share Extension, and Control Center widget.
public enum AppGroup {
    public static let id = "group.dev.yuler.airclipboard"
}

/// Keeps paired devices in the Keychain, this device only, shared through the App Group access group.
public struct PairingStore: Sendable {
    let service = "dev.yuler.airclipboard.pairing"
    let legacyAccount = "main"
    let registryAccount = "registry"
    let accessGroup: String?

    public init(accessGroup: String? = AppGroup.id) {
        self.accessGroup = accessGroup
    }

    private func baseQuery(account: String) -> [String: Any] {
        var q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecUseDataProtectionKeychain as String: true,
        ]
        if let accessGroup { q[kSecAttrAccessGroup as String] = accessGroup }
        return q
    }

    private func readData(account: String) throws(ClipError) -> Data? {
        var q = baseQuery(account: account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw .keychain(status) }
        return data
    }

    private func writeData(_ data: Data, account: String) throws(ClipError) {
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            kSecAttrSynchronizable as String: false,
        ]
        var status = SecItemUpdate(baseQuery(account: account) as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(baseQuery(account: account).merging(attrs) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw .keychain(status) }
    }

    private func deleteAccount(_ account: String) throws(ClipError) {
        let status = SecItemDelete(baseQuery(account: account) as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw .keychain(status) }
    }

    public func loadRegistry() throws(ClipError) -> PairingRegistry {
        if let data = try readData(account: registryAccount),
           let registry = try? JSONDecoder().decode(PairingRegistry.self, from: data) {
            return registry
        }
        // Migrate legacy single-pairing item if present.
        if let data = try readData(account: legacyAccount),
           let single = try? JSONDecoder().decode(Pairing.self, from: data) {
            let migrated = PairingRegistry(items: [single], activeID: single.id)
            try saveRegistry(migrated)
            try? deleteAccount(legacyAccount)
            return migrated
        }
        return PairingRegistry()
    }

    public func saveRegistry(_ registry: PairingRegistry) throws(ClipError) {
        if registry.items.isEmpty {
            try deleteAccount(registryAccount)
            try deleteAccount(legacyAccount)
            return
        }
        guard let data = try? JSONEncoder().encode(registry) else { throw .keychain(errSecParam) }
        try writeData(data, account: registryAccount)
    }

    public func load() throws(ClipError) -> Pairing? {
        try loadRegistry().active
    }

    public func save(_ pairing: Pairing) throws(ClipError) {
        var reg = try loadRegistry()
        reg.upsert(pairing)
        try saveRegistry(reg)
    }

    /// Leave: delete the local Master Secret(s).
    public func delete() throws(ClipError) {
        try deleteAccount(registryAccount)
        try deleteAccount(legacyAccount)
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
