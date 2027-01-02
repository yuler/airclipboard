import XCTest
@testable import AirClipboard

private final class FakeDaemonLauncher: DaemonLaunching {
    var requiresApproval = false
    var isLaunchAgentEnabled = false
    var registerError: Error?
    var fallbackError: Error?

    var registerCalls = 0
    var fallbackCalls = 0
    var terminateCalls = 0
    var replaceCalls = 0
    var unregisterCalls = 0

    var onFallbackLaunch: (() -> Void)?

    func registerLaunchAgent() throws {
        registerCalls += 1
        if let registerError { throw registerError }
    }

    func launchFallbackProcess() throws {
        fallbackCalls += 1
        if let fallbackError { throw fallbackError }
        onFallbackLaunch?()
    }

    func terminateFallbackProcess() {
        terminateCalls += 1
    }

    func replaceLaunchAgent() throws {
        replaceCalls += 1
    }

    func unregisterLaunchAgent() throws {
        unregisterCalls += 1
    }
}

final class DaemonFallbackTests: XCTestCase {
    func testResolveDaemonBinaryPrefersBundledHelperOverLocalBin() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ac-bin-resolve-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let bundleURL = root.appendingPathComponent("AirClipboard.app", isDirectory: true)
        let helperURL = bundleURL.appendingPathComponent("Contents/Helpers/airclipboard")
        let homeURL = root.appendingPathComponent("home", isDirectory: true)
        let localBinURL = homeURL.appendingPathComponent(".local/bin/airclipboard")

        try FileManager.default.createDirectory(at: localBinURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: localBinURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: localBinURL.path)

        // In release builds, must NOT fall back to user-writable ~/.local/bin/airclipboard
        XCTAssertNil(
            DaemonLauncher.resolveDaemonBinaryURL(
                bundleURL: bundleURL,
                homeDirectory: homeURL.path,
                allowLocalBinFallback: false
            )
        )

        // In dev builds, falls back to ~/.local/bin/airclipboard when bundled helper is absent
        XCTAssertEqual(
            DaemonLauncher.resolveDaemonBinaryURL(
                bundleURL: bundleURL,
                homeDirectory: homeURL.path,
                allowLocalBinFallback: true
            ),
            localBinURL
        )

        // When bundled helper exists and is executable, prefers it in both dev and release builds
        try FileManager.default.createDirectory(at: helperURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "#!/bin/sh\n".write(to: helperURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: helperURL.path)

        XCTAssertEqual(
            DaemonLauncher.resolveDaemonBinaryURL(
                bundleURL: bundleURL,
                homeDirectory: homeURL.path,
                allowLocalBinFallback: false
            ),
            helperURL
        )
    }

    @MainActor
    func testAttachFallsBackToDirectLaunchWhenLaunchAgentTimesOut() async throws {
        var daemonStarted = false
        let statusJSON = #"{"api_version":3,"daemon_version":"1.0","paired":true,"connected":true,"paused":false,"route":"direct","device_name":"Mac"}"#
        let server = try FakeSocketServer { req, fd in
            if !daemonStarted {
                FakeSocketServer.reply(fd, status: 503)
                return
            }
            switch (req.method, req.path) {
            case ("GET", "/status"):
                FakeSocketServer.reply(fd, body: statusJSON)
            case ("GET", "/recent"), ("GET", "/guest"):
                FakeSocketServer.reply(fd, body: "[]")
            default:
                FakeSocketServer.reply(fd, status: 404)
            }
        }

        let launcher = FakeDaemonLauncher()
        launcher.onFallbackLaunch = { daemonStarted = true }

        let model = AppModel(
            client: DaemonClient(socketPath: server.path),
            launcher: launcher,
            pollIntervalNanoseconds: 1_000_000,
            launchAgentPollAttempts: 2,
            fallbackPollAttempts: 3
        )

        await model.attach()

        XCTAssertEqual(launcher.registerCalls, 1)
        XCTAssertEqual(launcher.fallbackCalls, 1)
        XCTAssertEqual(model.attachment, .attached)
        XCTAssertEqual(model.status?.deviceName, "Mac")
    }

    @MainActor
    func testAttachFallsBackImmediatelyWhenLaunchAgentRequiresApproval() async throws {
        var daemonStarted = false
        let statusJSON = #"{"api_version":3,"daemon_version":"1.0","paired":false,"connected":false,"paused":false,"route":"","device_name":"Mac"}"#
        let server = try FakeSocketServer { req, fd in
            if !daemonStarted {
                FakeSocketServer.reply(fd, status: 503)
                return
            }
            switch (req.method, req.path) {
            case ("GET", "/status"):
                FakeSocketServer.reply(fd, body: statusJSON)
            case ("GET", "/recent"), ("GET", "/guest"):
                FakeSocketServer.reply(fd, body: "[]")
            default:
                FakeSocketServer.reply(fd, status: 404)
            }
        }

        let launcher = FakeDaemonLauncher()
        launcher.requiresApproval = true
        launcher.onFallbackLaunch = { daemonStarted = true }

        let model = AppModel(
            client: DaemonClient(socketPath: server.path),
            launcher: launcher,
            pollIntervalNanoseconds: 1_000_000,
            launchAgentPollAttempts: 1,
            fallbackPollAttempts: 3
        )

        await model.attach()

        XCTAssertEqual(launcher.fallbackCalls, 1)
        XCTAssertEqual(model.attachment, .attached)
    }

    @MainActor
    func testAttachReportsFailureWhenFallbackBinaryMissing() async {
        let launcher = FakeDaemonLauncher()
        launcher.fallbackError = DaemonLaunchError.binaryNotFound

        let model = AppModel(
            client: DaemonClient(socketPath: "/tmp/ac-missing-\(UUID().uuidString).sock"),
            launcher: launcher,
            pollIntervalNanoseconds: 1_000_000,
            launchAgentPollAttempts: 1,
            fallbackPollAttempts: 1
        )

        await model.attach()

        if case .failed = model.attachment {
            // expected
        } else {
            XCTFail("Expected .failed attachment, got \(model.attachment)")
        }
    }
}
