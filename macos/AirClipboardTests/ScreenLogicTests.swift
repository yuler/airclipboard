import XCTest
@testable import AirClipboard

private final class FakeLoginItemManager: LoginItemManaging {
    var isEnabled = false
    var requiresApproval = false
    var shouldFail = false

    func setEnabled(_ enabled: Bool) throws {
        if shouldFail {
            throw NSError(domain: "Test", code: 1, userInfo: [NSLocalizedDescriptionKey: "denied"])
        }
        isEnabled = enabled
    }
}

final class ScreenLogicTests: XCTestCase {
    func testSkipWarningFromEvent() {
        let concealed = DaemonEvent(type: "payload_skipped", reason: "concealed", ts: 100)
        XCTAssertEqual(SkipWarning.from(concealed), SkipWarning(reason: "concealed", size: nil, ts: 100))

        let tooLarge = DaemonEvent(type: "payload_skipped", reason: "too_large", size: 131072, ts: 200)
        XCTAssertEqual(SkipWarning.from(tooLarge), SkipWarning(reason: "too_large", size: 131072, ts: 200))

        let other = DaemonEvent(type: "clipboard_received", sender: "iPhone", route: "direct", ts: 300)
        XCTAssertNil(SkipWarning.from(other))
    }

    func testFormatCountdown() {
        XCTAssertEqual(formatCountdown(remaining: 598.9), "09:58")
        XCTAssertEqual(formatCountdown(remaining: 60), "01:00")
        XCTAssertEqual(formatCountdown(remaining: 0), "00:00")
        XCTAssertEqual(formatCountdown(remaining: -5), "00:00")
    }

    func testQRCodeGenerator() {
        XCTAssertNotNil(QRCodeGenerator.cgImage(for: "airclipboard://pair?s=test"))
        XCTAssertNil(QRCodeGenerator.cgImage(for: ""))
    }

    @MainActor
    func testAppModelSkipWarningAndDismiss() async {
        let model = AppModel(client: DaemonClient(socketPath: "/tmp/ac-unused.sock"), loginItem: FakeLoginItemManager())
        await model.handle(DaemonEvent(type: "payload_skipped", reason: "concealed", ts: 42))
        XCTAssertEqual(model.latestSkipWarning, SkipWarning(reason: "concealed", size: nil, ts: 42))

        model.dismissSkipWarning()
        XCTAssertNil(model.latestSkipWarning)
    }

    @MainActor
    func testAppModelLaunchAtLoginToggle() {
        let fake = FakeLoginItemManager()
        let model = AppModel(client: DaemonClient(socketPath: "/tmp/ac-unused.sock"), loginItem: fake)
        XCTAssertFalse(model.launchAtLogin)

        model.setLaunchAtLogin(true)
        XCTAssertTrue(model.launchAtLogin)
        XCTAssertTrue(fake.isEnabled)
        XCTAssertNil(model.loginItemError)

        fake.shouldFail = true
        model.setLaunchAtLogin(false)
        XCTAssertTrue(model.launchAtLogin)
        XCTAssertEqual(model.loginItemError, "denied")
    }

    @MainActor
    func testAppModelInitPairResetAndGuestFlows() async throws {
        var uriCounter = 0
        let statusJSON = #"{"api_version":2,"daemon_version":"1.0","paired":true,"connected":true,"paused":false,"route":"relay","device_name":"Mac"}"#
        let guestJSON = #"{"channel_id":"g42","mode":"read-once","guest_url":"https://relay.example/guest#c=g42&k=abc&m=r","expires_at":1900000000}"#
        let s = try FakeSocketServer { req, fd in
            switch (req.method, req.path) {
            case ("POST", "/init"), ("POST", "/reset"), ("POST", "/pair"), ("GET", "/status"):
                FakeSocketServer.reply(fd, body: statusJSON)
            case ("GET", "/pairing-uri"):
                uriCounter += 1
                FakeSocketServer.reply(fd, body: "{\"pairing_uri\":\"airclipboard://pair?s=v\(uriCounter)\"}")
            case ("GET", "/recent"):
                FakeSocketServer.reply(fd, body: "[]")
            case ("GET", "/guest"):
                FakeSocketServer.reply(fd, body: "[]")
            case ("POST", "/guest"):
                FakeSocketServer.reply(fd, body: guestJSON)
            case ("DELETE", "/guest/g42"):
                FakeSocketServer.reply(fd, body: #"{"ok":true}"#)
            default:
                FakeSocketServer.reply(fd, status: 404)
            }
        }

        let model = AppModel(client: DaemonClient(socketPath: s.path), loginItem: FakeLoginItemManager())

        await model.initNewChannel()
        XCTAssertEqual(model.screen, .pair)
        XCTAssertEqual(model.pairingURI, "airclipboard://pair?s=v1")

        await model.resetKey()
        XCTAssertEqual(model.pairingURI, "airclipboard://pair?s=v2")

        await model.createGuest(mode: .readOnce)
        XCTAssertEqual(model.guests.count, 1)
        XCTAssertEqual(model.guests.first?.channelId, "g42")

        await model.closeGuest(model.guests[0])
        XCTAssertTrue(model.guests.isEmpty)
    }

    @MainActor
    func testFriendlyErrorFormatting() {
        let html404 = "<!DOCTYPE html><html><head><title>404 Not Found</title></head><body><h1>404 Not Found</h1></body></html>"
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.serverError(404, html404)),
            "Service endpoint not found (404). Check your relay URL or update the daemon."
        )
        XCTAssertEqual(
            AppModel.broadcastErrorMessage(DaemonError.serverError(404, "404 page not found\n")),
            "Service endpoint not found (404). Check your relay URL or update the daemon."
        )
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.http(404)),
            "Service endpoint not found (404). Check your relay URL or update the daemon."
        )
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.serverError(502, "<html>502 Bad Gateway</html>")),
            "Service temporarily unavailable (502)."
        )
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.serverError(401, "unauthorized")),
            "unauthorized"
        )
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.http(403)),
            "Access denied (403). Check your relay token."
        )
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.http(413)),
            "Payload is too large to sync."
        )
        XCTAssertEqual(
            AppModel.broadcastErrorMessage(DaemonError.serverError(400, "clipboard is empty")),
            "Clipboard is empty."
        )
        XCTAssertEqual(
            AppModel.broadcastErrorMessage(DaemonError.serverError(409, "device not paired")),
            "Not paired to a group."
        )
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.serverError(500, "Line 1\nLine 2\nLine 3")),
            "Service temporarily unavailable (500)."
        )
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.unreachable),
            "Cannot reach the AirClipboard daemon."
        )
        XCTAssertEqual(
            AppModel.errorMessage(DaemonError.malformed),
            "Unexpected response from daemon."
        )
    }

    func testSettingsWindowFrameStore() {
        let suite = "dev.yuler.airclipboard.settings-frame.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertNil(SettingsWindowFrameStore.loadOrigin(from: defaults))

        let saved = NSPoint(x: 240, y: 180)
        SettingsWindowFrameStore.save(origin: saved, to: defaults)
        XCTAssertEqual(SettingsWindowFrameStore.loadOrigin(from: defaults), saved)

        let windowSize = NSSize(width: 480, height: 470)
        let primaryScreen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let secondaryScreen = NSRect(x: 1440, y: 0, width: 1920, height: 1080)

        // First open centers on the active screen.
        XCTAssertEqual(
            SettingsWindowFrameStore.resolvedOrigin(
                windowSize: windowSize,
                savedOrigin: nil,
                visibleScreens: [primaryScreen, secondaryScreen],
                activeScreenVisibleFrame: secondaryScreen
            ),
            NSPoint(x: 2160, y: 305)
        )

        // Valid saved origin on a connected screen is preserved.
        XCTAssertEqual(
            SettingsWindowFrameStore.resolvedOrigin(
                windowSize: windowSize,
                savedOrigin: saved,
                visibleScreens: [primaryScreen],
                activeScreenVisibleFrame: primaryScreen
            ),
            saved
        )

        // Saved origin on a disconnected monitor falls back to centering on the active screen.
        let offscreen = NSPoint(x: 2200, y: 300)
        XCTAssertEqual(
            SettingsWindowFrameStore.resolvedOrigin(
                windowSize: windowSize,
                savedOrigin: offscreen,
                visibleScreens: [primaryScreen],
                activeScreenVisibleFrame: primaryScreen
            ),
            NSPoint(x: 480, y: 215)
        )
    }

    func testCompactRelativeTimeFormatting() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(MediaFormatters.compactRelativeTime(from: 0, now: now), "")
        XCTAssertEqual(MediaFormatters.compactRelativeTime(from: 1_700_000_050, now: now), "0s")
        XCTAssertEqual(MediaFormatters.compactRelativeTime(from: 1_699_999_957, now: now), "43s")
        XCTAssertEqual(MediaFormatters.compactRelativeTime(from: 1_699_999_940, now: now), "1m")
        XCTAssertEqual(MediaFormatters.compactRelativeTime(from: 1_699_992_800, now: now), "2h")
        XCTAssertEqual(MediaFormatters.compactRelativeTime(from: 1_699_740_800, now: now), "3d")
    }

    func testCompactMediaSummaries() {
        let named = MediaFormatters.compactImageSummary(
            filename: "Photo.png",
            mime: "image/png",
            width: 1179,
            height: 2556,
            byteSize: 773_600
        )
        XCTAssertTrue(named.hasPrefix("Photo.png · 1179×2556 · "))

        let unnamed = MediaFormatters.compactImageSummary(
            filename: nil,
            mime: "image/png",
            width: 411,
            height: 233,
            byteSize: 28_900
        )
        XCTAssertTrue(unnamed.contains("411×233"))

        let fileSummary = MediaFormatters.compactFileSummary(filename: "report.pdf", byteSize: 4096)
        XCTAssertTrue(fileSummary.hasPrefix("report.pdf · "))
    }

    func testConnectedPeerRouteLabels() {
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: "direct"), String(localized: "LAN Direct"))
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: "lan"), String(localized: "LAN Direct"))
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: "relay"), String(localized: "Relay"))
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: "relay_connected"), String(localized: "Relay"))
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: "direct+relay"), String(localized: "LAN + Relay"))
        XCTAssertEqual(ConnectedPeersStrip.routeLabel(for: ""), "")
    }

    func testBlindRelayToggleLogic() {
        // Default OFF when relay_url is nil, empty, or whitespace.
        XCTAssertFalse(SettingsView.isRelayEnabled(for: nil))
        XCTAssertFalse(SettingsView.isRelayEnabled(for: ""))
        XCTAssertFalse(SettingsView.isRelayEnabled(for: "   "))
        XCTAssertTrue(SettingsView.isRelayEnabled(for: "https://relay.example.com"))

        // Only clear daemon config on disable when a relay_url is currently configured.
        XCTAssertFalse(SettingsView.shouldClearRelayOnDisable(currentStatusRelayURL: nil))
        XCTAssertFalse(SettingsView.shouldClearRelayOnDisable(currentStatusRelayURL: ""))
        XCTAssertTrue(SettingsView.shouldClearRelayOnDisable(currentStatusRelayURL: "https://relay.example.com"))

        // Saving with relay disabled always resolves to empty string; enabled trims whitespace.
        XCTAssertEqual(
            SettingsView.resolvedRelayURLForSave(relayEnabled: false, input: "https://relay.example.com"),
            ""
        )
        XCTAssertEqual(
            SettingsView.resolvedRelayURLForSave(relayEnabled: true, input: "  https://relay.example.com  "),
            "https://relay.example.com"
        )
        XCTAssertEqual(
            SettingsView.resolvedRelayURLForSave(relayEnabled: true, input: "   "),
            ""
        )
    }
}
