import XCTest
@testable import AirClipboard

final class AppIdentityTests: XCTestCase {
    func testDevBundleIdentifierDetection() {
        XCTAssertTrue(AppIdentity.isDevBundleIdentifier("dev.yuler.airclipboard.dev"))
        XCTAssertFalse(AppIdentity.isDevBundleIdentifier("dev.yuler.airclipboard"))
        XCTAssertFalse(AppIdentity.isDevBundleIdentifier("dev.yuler.airclipboard.tests"))
        XCTAssertFalse(AppIdentity.isDevBundleIdentifier(nil))
    }

    func testApplicationSupportDirectoryIsolation() {
        XCTAssertEqual(AppIdentity.applicationSupportDirectoryName(isDev: false), "AirClipboard")
        XCTAssertEqual(AppIdentity.applicationSupportDirectoryName(isDev: true), "airclipboard-dev")

        let prodURL = ClipboardHistoryStore.defaultStorageURL(isDev: false)
        let devURL = ClipboardHistoryStore.defaultStorageURL(isDev: true)
        XCTAssertTrue(prodURL.path.hasSuffix("/AirClipboard/history.json"))
        XCTAssertTrue(devURL.path.hasSuffix("/airclipboard-dev/history.json"))
    }

    func testPreviewDirectoryIsolation() {
        XCTAssertEqual(AppIdentity.previewDirectoryName(isDev: false), "AirClipboardPreview")
        XCTAssertEqual(AppIdentity.previewDirectoryName(isDev: true), "AirClipboardPreview-dev")
    }
}
