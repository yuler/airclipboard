import AppKit
import XCTest
@testable import AirClipboard

@MainActor
final class ClipboardHistoryStoreTests: XCTestCase {
    private var tempDir: URL!
    private var storageURL: URL!
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ac-history-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        storageURL = tempDir.appendingPathComponent("history.json")
        suiteName = "dev.yuler.airclipboard.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: tempDir)
    }

    func testDedupAndMoveToTop() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        store.record(text: "first", source: "Mac", isLocal: true)
        store.record(text: "second", source: "Mac", isLocal: true)
        store.record(text: "first", source: "Mac", isLocal: true)

        XCTAssertEqual(store.items.map(\.text), ["first", "second"])

        // Consecutive identical entry with same source is a no-op
        let topID = store.items[0].id
        store.record(text: "first", source: "Mac", isLocal: true)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertEqual(store.items[0].id, topID)
    }

    func testMaxFiftyItemsCap() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        for i in 1...65 {
            store.record(text: "item-\(i)", source: "Mac", isLocal: true)
        }

        XCTAssertEqual(store.items.count, ClipboardHistoryStore.maxItems)
        XCTAssertEqual(store.items.first?.text, "item-65")
        XCTAssertEqual(store.items.last?.text, "item-16")
    }

    func testDiskPersistenceAndFilePermissions() throws {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        store.record(text: "hello", source: "Mac", isLocal: true)
        store.record(text: "from phone", source: "iPhone", isLocal: false)

        XCTAssertTrue(FileManager.default.fileExists(atPath: storageURL.path))
        let attrs = try FileManager.default.attributesOfItem(atPath: storageURL.path)
        let perms = attrs[.posixPermissions] as? Int
        XCTAssertEqual(perms, 0o600)

        let reloaded = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        XCTAssertEqual(reloaded.items.map(\.text), ["from phone", "hello"])
        XCTAssertEqual(reloaded.items.map(\.source), ["iPhone", "Mac"])
    }

    func testMemoryOnlyToggleRemovesPersistedFile() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        store.record(text: "secret", source: "Mac", isLocal: true)
        XCTAssertTrue(FileManager.default.fileExists(atPath: storageURL.path))

        store.memoryOnly = true
        XCTAssertFalse(FileManager.default.fileExists(atPath: storageURL.path))

        store.record(text: "ephemeral", source: "Mac", isLocal: true)
        XCTAssertFalse(FileManager.default.fileExists(atPath: storageURL.path))

        // Reloading while memoryOnly is true should start empty
        let reloaded = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        XCTAssertTrue(reloaded.memoryOnly)
        XCTAssertTrue(reloaded.items.isEmpty)

        // Turning memoryOnly back off persists current items
        store.memoryOnly = false
        XCTAssertTrue(FileManager.default.fileExists(atPath: storageURL.path))
    }

    func testDeleteAndClearHistory() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        store.record(text: "one", source: "Mac", isLocal: true)
        store.record(text: "two", source: "Mac", isLocal: true)
        let targetID = store.items[0].id

        store.delete(id: targetID)
        XCTAssertEqual(store.items.map(\.text), ["one"])

        store.clearHistory()
        XCTAssertTrue(store.items.isEmpty)
    }

    func testMergeRemotePayloads() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        store.record(text: "local copy", source: "Mac", isLocal: true)

        let payloads = [
            RecentPayload(id: "r1", text: "from iphone", sender: "iPhone", direction: "in", route: "direct", ts: 100),
            RecentPayload(id: "r2", text: "from ipad", sender: "iPad", direction: "in", route: "relay", ts: 200),
        ]
        store.mergeRemotePayloads(payloads)
        XCTAssertEqual(store.items.map(\.text), ["from ipad", "from iphone", "local copy"])
        XCTAssertEqual(store.items[0].source, "iPad")
        XCTAssertFalse(store.items[0].isLocal)

        // Newer local copy followed by re-merging the same remote IDs should NOT re-promote old remotes
        store.record(text: "newest local", source: "Mac", isLocal: true)
        store.mergeRemotePayloads(payloads)
        XCTAssertEqual(store.items.first?.text, "newest local")
    }

    func testPrivacyFilter() {
        XCTAssertTrue(ClipboardHistoryStore.shouldIgnorePasteboardTypes([
            .string,
            NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
        ]))
        XCTAssertTrue(ClipboardHistoryStore.shouldIgnorePasteboardTypes([
            NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
        ]))
        XCTAssertTrue(ClipboardHistoryStore.shouldIgnorePasteboardTypes([
            NSPasteboard.PasteboardType("com.agilebits.onepassword"),
        ]))
        XCTAssertFalse(ClipboardHistoryStore.shouldIgnorePasteboardTypes([.string, .rtf]))
    }

    func testSearchFiltering() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        store.record(text: "https://example.com", source: "Mac", isLocal: true)
        store.record(text: "meeting notes", source: "iPhone", isLocal: false)

        XCTAssertEqual(store.filteredItems(matching: "").count, 2)
        XCTAssertEqual(store.filteredItems(matching: "example").map(\.text), ["https://example.com"])
        XCTAssertEqual(store.filteredItems(matching: "iphone").map(\.text), ["meeting notes"])
    }

    func testSyncFromSharedGroupIncludesImagesAndThumbnails() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        let payloads = [
            RecentPayload(
                id: "img-1",
                kind: "image",
                mime: "image/png",
                filename: "screenshot.png",
                byteSize: 4096,
                width: 1280,
                height: 720,
                sender: "iPhone",
                direction: "received",
                route: "direct",
                ts: 200
            ),
            RecentPayload(id: "txt-1", text: "hello", sender: "Mac", direction: "sent", route: "direct", ts: 100),
        ]
        store.syncFromSharedGroup(payloads)
        XCTAssertEqual(store.items.count, 2)
        XCTAssertTrue(store.items[0].isImage)
        XCTAssertEqual(store.items[0].width, 1280)
        XCTAssertEqual(store.items[0].height, 720)
        XCTAssertEqual(store.filteredItems(matching: "image").map(\.remoteID), ["img-1"])
        XCTAssertEqual(store.filteredItems(matching: "图片").map(\.remoteID), ["img-1"])
        XCTAssertEqual(store.filteredItems(matching: "1280").map(\.remoteID), ["img-1"])

        store.storeThumbnail(NSImage(size: NSSize(width: 10, height: 10)), for: "img-1")
        XCTAssertNotNil(store.thumbnail(for: "img-1"))
        store.syncFromSharedGroup([payloads[1]])
        XCTAssertNil(store.thumbnail(for: "img-1"))
    }

    func testMediaFormattersSummaryAndUniqueURL() throws {
        let summary = MediaFormatters.imageSummary(mime: "image/png", width: 800, height: 600, byteSize: 2048)
        XCTAssertTrue(summary.contains("PNG"))
        XCTAssertTrue(summary.contains("800×600"))

        let first = tempDir.appendingPathComponent("photo.png")
        try Data("a".utf8).write(to: first)
        let unique = MediaFormatters.uniqueURL(in: tempDir, preferredFilename: "photo.png")
        XCTAssertEqual(unique.lastPathComponent, "photo (2).png")
    }
}
