import AppKit
import XCTest
@testable import AirClipboard

final class HistoryRaycastUXTests: XCTestCase {
    func testDateGroupingBucketsAndPreservesFlatIndices() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = cal.date(from: DateComponents(year: 2026, month: 6, day: 20, hour: 15, minute: 0))!

        let today = HistoryItem(text: "today", source: "Mac", isLocal: true, timestamp: now.addingTimeInterval(-300))
        let yesterday = HistoryItem(
            text: "yesterday",
            source: "Mac",
            isLocal: true,
            timestamp: cal.date(byAdding: .day, value: -1, to: now)!
        )
        let prev7 = HistoryItem(
            text: "prev7",
            source: "Mac",
            isLocal: true,
            timestamp: cal.date(byAdding: .day, value: -4, to: now)!
        )
        let prev30 = HistoryItem(
            text: "prev30",
            source: "Mac",
            isLocal: true,
            timestamp: cal.date(byAdding: .day, value: -15, to: now)!
        )
        let older = HistoryItem(
            text: "older",
            source: "Mac",
            isLocal: true,
            timestamp: cal.date(byAdding: .day, value: -45, to: now)!
        )

        let sections = HistoryDateSection.group([today, yesterday, prev7, prev30, older], now: now, calendar: cal)
        XCTAssertEqual(sections.map(\.bucket), [.today, .yesterday, .previous7Days, .previous30Days, .older])
        XCTAssertEqual(sections.flatMap(\.entries).map(\.index), [0, 1, 2, 3, 4])
    }

    func testPrimaryActionTitleAdaptsToAppAndItemState() {
        let textItem = HistoryItem(text: "hello", source: "Mac", isLocal: true)
        XCTAssertEqual(
            HistoryActionCatalog.primaryActionTitle(for: textItem, targetAppName: "Rex", autoPasteEnabled: true),
            "Paste to Rex"
        )
        XCTAssertEqual(
            HistoryActionCatalog.primaryActionTitle(for: textItem, targetAppName: nil, autoPasteEnabled: true),
            "Paste"
        )
        XCTAssertEqual(
            HistoryActionCatalog.primaryActionTitle(for: textItem, targetAppName: "Rex", autoPasteEnabled: false),
            "Copy to Clipboard"
        )

        let lanItem = HistoryItem(
            remoteID: "r1",
            kind: .file,
            mime: "video/mp4",
            filename: "clip.mp4",
            byteSize: 58_000_000,
            lanOnly: true,
            imagePath: nil,
            source: "iPhone",
            isLocal: false,
            origin: .synced
        )
        XCTAssertEqual(
            HistoryActionCatalog.primaryActionTitle(for: lanItem, targetAppName: "Rex", autoPasteEnabled: true),
            "Download (LAN)"
        )
    }

    func testActionCatalogShortcutsAndSearchFilter() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("airclipboard-test-\(UUID().uuidString).mp4")
        try Data([0x00, 0x01, 0x02]).write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let videoItem = HistoryItem(
            kind: .file,
            mime: "video/mp4",
            filename: tempURL.lastPathComponent,
            byteSize: 58_000_000,
            duration: 12.0,
            imagePath: tempURL.path,
            source: "Mac",
            isLocal: true,
            origin: .localOnly
        )

        let actions = HistoryActionCatalog.actions(
            for: videoItem,
            targetAppName: "Rex",
            autoPasteEnabled: true,
            isPaired: true,
            activeGroupName: "Work"
        )

        let byID = Dictionary(uniqueKeysWithValues: actions.map { ($0.id, $0) })
        XCTAssertEqual(byID[.paste]?.shortcutKeys, ["↵"])
        XCTAssertEqual(byID[.copy]?.shortcutKeys, ["⌘", "↵"])
        XCTAssertEqual(byID[.pasteAndKeepOpen]?.shortcutKeys, ["⌥", "↵"])
        XCTAssertEqual(byID[.broadcast]?.shortcutKeys, ["⌘", "B"])
        XCTAssertEqual(byID[.openPreview]?.shortcutKeys, ["⌘", "O"])
        XCTAssertEqual(byID[.revealInFinder]?.shortcutKeys, ["⇧", "⌘", "R"])
        XCTAssertEqual(byID[.saveToDownloads]?.shortcutKeys, ["⌘", "S"])
        XCTAssertEqual(byID[.saveAs]?.shortcutKeys, ["⇧", "⌘", "S"])
        XCTAssertEqual(byID[.delete]?.shortcutKeys, ["⌘", "⌫"])

        let filtered = HistoryActionCatalog.filter(actions, query: "finder")
        XCTAssertEqual(filtered.map(\.id), [.revealInFinder])
    }

    func testHistoryItemURLDetection() {
        let link = HistoryItem(text: "https://github.com/yuler/airclipboard", source: "Mac", isLocal: true)
        let plain = HistoryItem(text: "check https://example.com later", source: "Mac", isLocal: true)
        XCTAssertTrue(link.isURL)
        XCTAssertFalse(plain.isURL)
    }

    @MainActor
    func testBroadcastSelectedItemUsesCurrentSelectionAndIgnoresEmptyFilter() async {
        let suite = "HistoryRaycastUXTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("ac-history-\(UUID().uuidString).json")
        let store = ClipboardHistoryStore(storageURL: tempURL, userDefaults: defaults, startMonitoring: false)
        store.memoryOnly = true
        store.record(text: "first", source: "Mac", isLocal: true)
        store.record(text: "second", source: "Mac", isLocal: true)
        let model = AppModel(client: DaemonClient(socketPath: "/tmp/ac-unused.sock"))

        var broadcasted: [String] = []
        let controller = HistoryPanelController(
            store: store,
            model: model,
            onBroadcast: { item in
                broadcasted.append(item.text)
                return .success("Broadcast")
            }
        )

        // Select the second item ("first", since store prepends newest) while Actions Menu is open.
        controller.state.selectedIndex = 1
        controller.state.isActionsMenuOpen = true
        controller.state.actionsQuery = "bro"
        controller.broadcastSelectedItem()
        await Task.yield()
        try? await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertFalse(controller.state.isActionsMenuOpen)
        XCTAssertEqual(controller.state.actionsQuery, "")
        XCTAssertEqual(broadcasted, ["first"])

        // When search yields no items, broadcastSelectedItem is a no-op.
        controller.state.query = "no-match-xyz"
        controller.state.selectedIndex = 0
        controller.broadcastSelectedItem()
        await Task.yield()
        try? await Task.sleep(nanoseconds: 20_000_000)

        XCTAssertEqual(broadcasted, ["first"])
    }

    func testPasteboardFileURLExtraction() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("airclipboard-pb-\(UUID().uuidString).mp4")
        try Data([0x01, 0x02]).write(to: tempURL)
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let pb = NSPasteboard.withUniqueName()
        pb.clearContents()
        pb.writeObjects([tempURL as NSURL])

        let extracted = AppModel.pasteboardFileURLs(from: pb)
        XCTAssertEqual(extracted.map(\.standardizedFileURL.path), [tempURL.standardizedFileURL.path])
    }
}
