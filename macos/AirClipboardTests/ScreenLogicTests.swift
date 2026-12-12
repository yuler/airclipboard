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
}
