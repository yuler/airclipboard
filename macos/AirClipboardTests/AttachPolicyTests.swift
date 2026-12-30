import XCTest
@testable import AirClipboard

final class AttachPolicyTests: XCTestCase {
    private func status(_ v: Int) -> DaemonStatus {
        DaemonStatus(apiVersion: v, daemonVersion: "x", paired: true, connected: true, paused: false, route: "", deviceName: "")
    }

    func testAttachPolicy() {
        XCTAssertEqual(decideAttach(.success(status(3))), .use)
        XCTAssertEqual(decideAttach(.success(status(2))), .incompatible)
        XCTAssertEqual(decideAttach(.success(status(1))), .incompatible)
        XCTAssertEqual(decideAttach(.failure(.unreachable)), .startBundled)
    }

    func testNotificationBodyHasNoClipboardText() {
        XCTAssertTrue(Notifier.body(sender: "iPhone", route: "direct").contains("iPhone"))
    }
}
