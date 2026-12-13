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
}
