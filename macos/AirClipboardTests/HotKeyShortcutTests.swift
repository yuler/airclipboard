import Carbon.HIToolbox
import XCTest
@testable import AirClipboard

@MainActor
final class HotKeyShortcutTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suiteName: String!

    override func setUpWithError() throws {
        suiteName = "dev.yuler.airclipboard.hotkey.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)!
    }

    override func tearDownWithError() throws {
        defaults.removePersistentDomain(forName: suiteName)
    }

    func testDefaultShortcutFormatting() {
        XCTAssertEqual(HotKeyShortcut.defaultShortcut.displayString, "⇧⌘V")
        XCTAssertEqual(HotKeyShortcut.defaultBroadcastShortcut.displayString, "⌥⇧C")
    }

    func testCustomShortcutFormatting() {
        let custom = HotKeyShortcut(
            keyCode: UInt32(kVK_ANSI_K),
            carbonModifiers: UInt32(controlKey | optionKey | cmdKey)
        )
        XCTAssertEqual(custom.displayString, "⌃⌥⌘K")

        let space = HotKeyShortcut(
            keyCode: UInt32(kVK_Space),
            carbonModifiers: UInt32(shiftKey | cmdKey)
        )
        XCTAssertEqual(space.displayString, "⇧⌘Space")
    }

    func testManagerPersistenceAndReset() {
        let manager = HotKeyManager(userDefaults: defaults, registerSystemHotKey: false)
        XCTAssertEqual(manager.shortcut, .defaultShortcut)
        XCTAssertTrue(manager.isEnabled)
        XCTAssertEqual(manager.broadcastShortcut, .defaultBroadcastShortcut)
        XCTAssertTrue(manager.isBroadcastEnabled)

        let custom = HotKeyShortcut(
            keyCode: UInt32(kVK_ANSI_H),
            carbonModifiers: UInt32(optionKey | cmdKey)
        )
        manager.updateShortcut(custom)
        manager.setEnabled(false)

        let reloaded = HotKeyManager(userDefaults: defaults, registerSystemHotKey: false)
        XCTAssertEqual(reloaded.shortcut, custom)
        XCTAssertFalse(reloaded.isEnabled)

        reloaded.resetToDefault()
        XCTAssertEqual(reloaded.shortcut, .defaultShortcut)
    }

    func testRegistrationConflictDetectionAndRecovery() {
        var failingKeyCode: UInt32? = UInt32(kVK_ANSI_C)
        let backend = HotKeyRegistrationBackend(
            register: { keyCode, _, _ in
                if keyCode == failingKeyCode {
                    return (OSStatus(eventHotKeyExistsErr), nil)
                }
                return (noErr, nil)
            },
            unregister: { _ in }
        )

        let manager = HotKeyManager(userDefaults: defaults, registerSystemHotKey: true, backend: backend)
        XCTAssertNil(manager.shortcutRegistrationError)
        XCTAssertNotNil(manager.broadcastRegistrationError)
        XCTAssertTrue(manager.broadcastRegistrationError?.contains("⌥⇧C") == true)

        // Switching to a non-conflicting shortcut clears the error.
        let freeShortcut = HotKeyShortcut(
            keyCode: UInt32(kVK_ANSI_B),
            carbonModifiers: UInt32(optionKey | shiftKey)
        )
        manager.updateBroadcastShortcut(freeShortcut)
        XCTAssertNil(manager.broadcastRegistrationError)

        // Colliding with the History Panel shortcut reports an internal conflict.
        failingKeyCode = nil
        manager.updateBroadcastShortcut(manager.shortcut)
        XCTAssertNotNil(manager.broadcastRegistrationError)

        // Disabling clears the conflict error.
        manager.setBroadcastEnabled(false)
        XCTAssertNil(manager.broadcastRegistrationError)
    }

    func testSuspensionUnregistersAndReregisters() {
        var registerCount = 0
        let backend = HotKeyRegistrationBackend(
            register: { _, _, _ in
                registerCount += 1
                return (noErr, nil)
            },
            unregister: { _ in }
        )

        let manager = HotKeyManager(userDefaults: defaults, registerSystemHotKey: true, backend: backend)
        XCTAssertEqual(registerCount, 2)

        manager.setSuspended(true)
        XCTAssertEqual(registerCount, 2)

        manager.setSuspended(false)
        XCTAssertEqual(registerCount, 4)
    }
}
