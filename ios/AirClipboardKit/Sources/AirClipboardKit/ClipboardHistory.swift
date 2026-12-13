import Foundation

/// Where a clipboard history entry originated.
public enum ClipboardHistorySource: String, Codable, Equatable, Sendable {
    case clipboard
    case pushed
    case pulled
    case shared
}

/// A single plain-text entry stored in the shared iOS clipboard history.
public struct ClipboardHistoryItem: Codable, Identifiable, Equatable, Sendable {
    public var id: UUID
    public var text: String
    public var source: ClipboardHistorySource
    public var deviceName: String?
    public var timestamp: Date

    public init(
        id: UUID = UUID(),
        text: String,
        source: ClipboardHistorySource,
        deviceName: String? = nil,
        timestamp: Date = .now
    ) {
        self.id = id
        self.text = text
        self.source = source
        self.deviceName = deviceName
        self.timestamp = timestamp
    }
}

/// Persists recent plain-text clipboard items in the shared App Group UserDefaults so the
/// host app, Share Extension, Shortcuts, and Control Center share one history.
public struct ClipboardHistoryStore: Sendable {
    public static let maxItems = 20
    public static let maxTextBytes = ClipClient.maxTextBytes

    private let itemsKey = "clipboardHistoryItems"
    private let autoCaptureKey = "clipboardHistoryAutoCapture"
    private let suite: String?

    public init(suite: String? = AppGroup.id) {
        self.suite = suite
    }

    private var defaults: UserDefaults {
        suite.flatMap(UserDefaults.init(suiteName:)) ?? .standard
    }

    /// Whether the app automatically reads the system clipboard on foreground when text is present.
    public var autoCaptureClipboard: Bool {
        get {
            guard defaults.object(forKey: autoCaptureKey) != nil else { return true }
            return defaults.bool(forKey: autoCaptureKey)
        }
        nonmutating set {
            defaults.set(newValue, forKey: autoCaptureKey)
        }
    }

    /// Returns stored history items ordered newest first.
    public func load() -> [ClipboardHistoryItem] {
        guard let data = defaults.data(forKey: itemsKey),
              let items = try? JSONDecoder().decode([ClipboardHistoryItem].self, from: data)
        else { return [] }
        return items
    }

    /// Records `text` at the top of history, deduplicating exact matches and enforcing size/count limits.
    /// Ignores empty, whitespace-only, or >64 KB text.
    @discardableResult
    public func record(
        text: String,
        source: ClipboardHistorySource,
        deviceName: String? = nil,
        timestamp: Date = .now
    ) -> [ClipboardHistoryItem] {
        var items = load()
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return items }
        guard text.utf8.count <= Self.maxTextBytes else { return items }

        let cleanedDevice = deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedDevice = (cleanedDevice?.isEmpty == false) ? cleanedDevice : nil

        items.removeAll { $0.text == text }
        let entry = ClipboardHistoryItem(
            text: text,
            source: source,
            deviceName: normalizedDevice,
            timestamp: timestamp
        )
        items.insert(entry, at: 0)
        if items.count > Self.maxItems {
            items = Array(items.prefix(Self.maxItems))
        }
        save(items)
        return items
    }

    @discardableResult
    public func remove(id: UUID) -> [ClipboardHistoryItem] {
        var items = load()
        items.removeAll { $0.id == id }
        save(items)
        return items
    }

    public func clear() {
        defaults.removeObject(forKey: itemsKey)
    }

    private func save(_ items: [ClipboardHistoryItem]) {
        if items.isEmpty {
            defaults.removeObject(forKey: itemsKey)
            return
        }
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: itemsKey)
        }
    }
}
