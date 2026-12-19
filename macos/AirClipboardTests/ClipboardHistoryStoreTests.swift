import AppKit
import ImageIO
import UniformTypeIdentifiers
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

    func testMaxItemsCap() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        for i in 1...115 {
            store.record(
                text: "item-\(i)",
                source: "Mac",
                isLocal: true,
                timestamp: Date(timeIntervalSince1970: TimeInterval(1000 + i))
            )
        }

        XCTAssertEqual(store.items.count, ClipboardHistoryStore.maxItems)
        XCTAssertEqual(store.items.first?.text, "item-115")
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
        store.record(text: "local copy", source: "Mac", isLocal: true, timestamp: Date(timeIntervalSince1970: 50))

        let payloads = [
            RecentPayload(id: "r1", text: "from iphone", sender: "iPhone", direction: "in", route: "direct", ts: 100),
            RecentPayload(id: "r2", text: "from ipad", sender: "iPad", direction: "in", route: "relay", ts: 200),
        ]
        store.mergeRemotePayloads(payloads)
        XCTAssertEqual(store.items.map(\.text), ["from ipad", "from iphone", "local copy"])
        XCTAssertEqual(store.items[0].source, "iPad")
        XCTAssertFalse(store.items[0].isLocal)

        // Newer local copy followed by re-merging the same remote IDs should NOT re-promote old remotes
        store.record(text: "newest local", source: "Mac", isLocal: true, timestamp: Date(timeIntervalSince1970: 300))
        store.mergeRemotePayloads(payloads)
        XCTAssertEqual(store.items.first?.text, "newest local")
    }

    func testSyncFromSharedGroupMergesAndDeduplicatesLocalHistory() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        store.record(text: "only local", source: "Mac", isLocal: true, timestamp: Date(timeIntervalSince1970: 100))
        store.record(text: "shared text", source: "Mac", isLocal: true, timestamp: Date(timeIntervalSince1970: 200))

        let groupA = [
            RecentPayload(id: "g1", text: "shared text", sender: "Mac", direction: "sent", route: "relay", ts: 210),
            RecentPayload(id: "g2", text: "from iphone", sender: "iPhone", direction: "received", route: "direct", ts: 300),
        ]
        store.syncFromSharedGroup(groupA)

        // Deduplicated: "shared text" appears once as synced, plus "from iphone" (synced) and "only local" (localOnly)
        XCTAssertEqual(store.items.map(\.text), ["from iphone", "shared text", "only local"])
        XCTAssertEqual(store.items.map(\.origin), [.synced, .synced, .localOnly])

        // Filter tabs
        XCTAssertEqual(store.filteredItems(matching: "", filter: .all).count, 3)
        XCTAssertEqual(store.filteredItems(matching: "", filter: .local).map(\.text), ["shared text", "only local"])
        XCTAssertEqual(store.filteredItems(matching: "", filter: .group).map(\.text), ["from iphone", "shared text"])

        // Switching to an empty group preserves all local items as localOnly
        store.syncFromSharedGroup([])
        XCTAssertEqual(store.items.map(\.text), ["shared text", "only local"])
        XCTAssertEqual(store.items.map(\.origin), [.localOnly, .localOnly])
    }

    func testImageRecordingPersistenceAndMemoryOnly() throws {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        let pngData = try makeTestPNGData(width: 8, height: 6)

        store.recordImage(data: pngData, mime: "image/png", source: "Mac")
        XCTAssertEqual(store.items.count, 1)
        let item = try XCTUnwrap(store.items.first)
        XCTAssertEqual(item.kind, .image)
        XCTAssertEqual(item.width, 8)
        XCTAssertEqual(item.height, 6)
        XCTAssertEqual(item.origin, .localOnly)
        let savedPath = try XCTUnwrap(item.imagePath)
        XCTAssertTrue(FileManager.default.fileExists(atPath: savedPath))
        XCTAssertNotNil(store.image(for: item))

        // Reloading from disk preserves image metadata and file
        let reloaded = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        XCTAssertEqual(reloaded.items.count, 1)
        XCTAssertEqual(reloaded.items.first?.kind, .image)
        XCTAssertNotNil(reloaded.image(for: reloaded.items[0]))

        // Toggling memoryOnly removes disk files but keeps image readable in memory
        store.memoryOnly = true
        XCTAssertFalse(FileManager.default.fileExists(atPath: savedPath))
        let memItem = try XCTUnwrap(store.items.first)
        XCTAssertNil(memItem.imagePath)
        XCTAssertEqual(store.imageData(for: memItem), pngData)
    }

    func testFinderFileCopySkipped() {
        XCTAssertTrue(ClipboardHistoryStore.isFinderFileCopy([.fileURL, .tiff, .string]))
        XCTAssertFalse(ClipboardHistoryStore.isFinderFileCopy([.png]))
        XCTAssertFalse(ClipboardHistoryStore.isFinderFileCopy([.string]))
    }

    private func makeTestPNGData(width: Int, height: Int) throws -> Data {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let png = rep.representation(using: .png, properties: [:]) else {
            throw NSError(domain: "Test", code: 1)
        }
        return png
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

    func testRemoteImageCacheSurvivesSyncFromSharedGroupUUIDRegeneration() {
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        let payload = RecentPayload(
            id: "img-remote-1",
            kind: "image",
            mime: "image/png",
            filename: "Photo.png",
            byteSize: 1024,
            width: 100,
            height: 80,
            savedPath: nil,
            sender: "iPhone 14 Pro",
            direction: "received",
            route: "relay",
            ts: 300
        )
        store.syncFromSharedGroup([payload])
        XCTAssertNil(store.image(for: store.items[0]))

        let img = NSImage(size: NSSize(width: 100, height: 80))
        let prevRev = store.remoteImageRevision
        store.storeRemoteImage(img, for: "img-remote-1")
        XCTAssertNotEqual(store.remoteImageRevision, prevRev)
        XCTAssertNotNil(store.image(for: store.items[0]))

        // Re-sync creates a new UUID for the HistoryItem, but cache stays hit via remoteID.
        let oldID = store.items[0].id
        store.syncFromSharedGroup([payload])
        XCTAssertNotEqual(store.items[0].id, oldID)
        XCTAssertNotNil(store.image(for: store.items[0]))
    }

    func testLoadFullImageFallsBackToDaemonRecentMediaEndpoint() async throws {
        // Build a minimal valid 1x1 PNG.
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 2,
            pixelsHigh: 2,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        let pngData = rep.representation(using: .png, properties: [:])!

        let server = try FakeSocketServer { req, fd in
            if req.method == "GET" && req.path == "/recent/img-42/media" {
                FakeSocketServer.replyData(fd, body: pngData, contentType: "image/png")
            } else {
                FakeSocketServer.reply(fd, status: 404, body: "not found")
            }
        }

        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        let model = AppModel(client: DaemonClient(socketPath: server.path), history: store)
        let loaded = await model.loadFullImage(id: "img-42", savedPath: "/nonexistent/path/img-42.png")
        withExtendedLifetime(server) {}
        XCTAssertNotNil(loaded)
        XCTAssertNotNil(store.remoteImage(for: "img-42"))
        XCTAssertNotNil(store.thumbnail(for: "img-42"))
    }

    func testDaemonVersionCheckAndRouteLabel() {
        XCTAssertTrue(DaemonVersionCheck.isOlder(daemon: "0.1.0", than: "0.1.1"))
        XCTAssertTrue(DaemonVersionCheck.isOlder(daemon: "cli-v0.1.0", than: "0.1.1"))
        XCTAssertTrue(DaemonVersionCheck.isOlder(daemon: "v0.1.0", than: "0.2.0"))
        XCTAssertFalse(DaemonVersionCheck.isOlder(daemon: "0.1.1", than: "0.1.1"))
        XCTAssertFalse(DaemonVersionCheck.isOlder(daemon: "0.2.0", than: "0.1.1"))
        XCTAssertFalse(DaemonVersionCheck.isOlder(daemon: "dev", than: "0.1.1"))
        XCTAssertFalse(DaemonVersionCheck.isOlder(daemon: nil, than: "0.1.1"))

        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: "direct"), "LAN")
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: "lan"), "LAN")
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: "relay"), "Relay")
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: ""), "")
    }

    func testSelfEchoSuppressedByInternalMarkerAndExternalCopyCaptured() throws {
        let pb = NSPasteboard(name: NSPasteboard.Name("dev.yuler.airclipboard.test.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }

        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        // Sync pasteboard baseline before daemon write.
        pb.clearContents()
        store.pollPasteboard(pasteboard: pb)
        XCTAssertTrue(store.items.isEmpty)

        // Simulate daemon writing a received image with the internal marker.
        let png = try makeTestPNGData(width: 8, height: 6)
        pb.clearContents()
        pb.declareTypes([.png, ClipboardHistoryStore.internalPasteboardType], owner: nil)
        pb.setData(png, forType: .png)
        pb.setData(Data(), forType: ClipboardHistoryStore.internalPasteboardType)
        store.pollPasteboard(pasteboard: pb)
        XCTAssertTrue(store.items.isEmpty, "daemon-tagged image write must not create a Local item")

        // Simulate daemon writing received text with the internal marker.
        pb.clearContents()
        pb.setString("hello from phone", forType: .string)
        pb.setData(Data(), forType: ClipboardHistoryStore.internalPasteboardType)
        store.pollPasteboard(pasteboard: pb)
        XCTAssertTrue(store.items.isEmpty, "daemon-tagged text write must not create a Local item")

        // External copy of the exact same text (no internal marker) MUST be captured.
        pb.clearContents()
        pb.setString("hello from phone", forType: .string)
        store.pollPasteboard(pasteboard: pb)
        XCTAssertEqual(store.items.map(\.text), ["hello from phone"])
        XCTAssertEqual(store.items.first?.origin, .localOnly)

        // Re-copying an older item via writeToPasteboard tags it and does not reorder or duplicate.
        let olderItem = store.items[0]
        XCTAssertEqual(olderItem.text, "hello from phone")
        store.record(text: "newer item", source: "Mac", isLocal: true, timestamp: olderItem.timestamp.addingTimeInterval(0.01))
        XCTAssertEqual(store.items.map(\.text), ["newer item", "hello from phone"])
        store.writeToPasteboard(olderItem, pasteboard: pb)
        XCTAssertTrue(pb.types?.contains(ClipboardHistoryStore.internalPasteboardType) == true)
        store.pollPasteboard(pasteboard: pb)
        XCTAssertEqual(store.items.map(\.text), ["newer item", "hello from phone"])

        // Subsequent external Cmd+C of the exact same text is still captured normally.
        Thread.sleep(forTimeInterval: 0.02)
        pb.clearContents()
        pb.setString("hello from phone", forType: .string)
        store.pollPasteboard(pasteboard: pb)
        XCTAssertEqual(store.items.map(\.text), ["hello from phone", "newer item"])
    }

    func testEXIFOrientationBakingAndDimensions() throws {
        let oriented6 = try makeTestJPEGData(width: 8, height: 4, orientation: 6)
        let oriented8 = try makeTestJPEGData(width: 8, height: 4, orientation: 8)
        let oriented3 = try makeTestJPEGData(width: 8, height: 4, orientation: 3)

        XCTAssertEqual(HistoryStorage.exifOrientation(from: oriented6), 6)
        XCTAssertEqual(HistoryStorage.exifOrientation(from: oriented8), 8)
        XCTAssertEqual(HistoryStorage.exifOrientation(from: oriented3), 3)

        let dims6 = HistoryStorage.imageDimensions(from: oriented6)
        XCTAssertEqual(dims6.0, 4)
        XCTAssertEqual(dims6.1, 8)

        let dims8 = HistoryStorage.imageDimensions(from: oriented8)
        XCTAssertEqual(dims8.0, 4)
        XCTAssertEqual(dims8.1, 8)

        let dims3 = HistoryStorage.imageDimensions(from: oriented3)
        XCTAssertEqual(dims3.0, 8)
        XCTAssertEqual(dims3.1, 4)

        let baked = try XCTUnwrap(HistoryStorage.pngDataBakingOrientation(from: oriented6))
        let bakedDims = HistoryStorage.imageDimensions(from: baked)
        XCTAssertEqual(bakedDims.0, 4)
        XCTAssertEqual(bakedDims.1, 8)
        XCTAssertEqual(HistoryStorage.exifOrientation(from: baked), 1)

        let thumb = try XCTUnwrap(MediaFormatters.makeThumbnail(from: oriented6, maxPixelSize: 64))
        XCTAssertGreaterThan(thumb.size.height, thumb.size.width)

        // Extracting an oriented JPEG from the pasteboard bakes orientation into PNG.
        let pb = NSPasteboard(name: NSPasteboard.Name("dev.yuler.airclipboard.exif.\(UUID().uuidString)"))
        defer { pb.releaseGlobally() }
        let jpegType = NSPasteboard.PasteboardType("public.jpeg")
        pb.clearContents()
        pb.setData(oriented6, forType: jpegType)
        let extracted = try XCTUnwrap(HistoryStorage.extractImage(from: pb, jpegType: jpegType))
        XCTAssertEqual(extracted.1, "image/png")
        let extractedDims = HistoryStorage.imageDimensions(from: extracted.0)
        XCTAssertEqual(extractedDims.0, 4)
        XCTAssertEqual(extractedDims.1, 8)

        // writeToPasteboard bakes JPEG EXIF orientation to upright PNG and sets internal marker.
        let store = ClipboardHistoryStore(storageURL: storageURL, userDefaults: defaults)
        let id = UUID()
        store.inMemoryImages[id] = oriented6
        let item = HistoryItem(
            id: id,
            remoteID: "remote-exif-6",
            kind: .image,
            mime: "image/jpeg",
            filename: "Photo.jpg",
            byteSize: oriented6.count,
            width: 4,
            height: 8,
            source: "iPhone 14 Pro",
            isLocal: false,
            origin: .synced
        )
        store.writeToPasteboard(item, pasteboard: pb)
        XCTAssertTrue(pb.types?.contains(ClipboardHistoryStore.internalPasteboardType) == true)
        let writtenPNG = try XCTUnwrap(pb.data(forType: .png))
        let writtenDims = HistoryStorage.imageDimensions(from: writtenPNG)
        XCTAssertEqual(writtenDims.0, 4)
        XCTAssertEqual(writtenDims.1, 8)
        XCTAssertEqual(HistoryStorage.exifOrientation(from: writtenPNG), 1)
    }

    private func makeTestJPEGData(width: Int, height: Int, orientation: Int) throws -> Data {
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ), let cgImage = rep.cgImage else {
            throw NSError(domain: "Test", code: 2)
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw NSError(domain: "Test", code: 3)
        }
        let props: [CFString: Any] = [
            kCGImagePropertyOrientation: orientation,
        ]
        CGImageDestinationAddImage(dest, cgImage, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw NSError(domain: "Test", code: 4)
        }
        return data as Data
    }
}
