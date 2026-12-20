import AppKit
import Carbon.HIToolbox
import Foundation

struct HotKeyShortcut: Codable, Equatable {
    var keyCode: UInt32
    var carbonModifiers: UInt32

    static let defaultShortcut = HotKeyShortcut(
        keyCode: UInt32(kVK_ANSI_V),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    static let defaultBroadcastShortcut = HotKeyShortcut(
        keyCode: UInt32(kVK_ANSI_C),
        carbonModifiers: UInt32(cmdKey | shiftKey)
    )

    static func carbonModifiers(from flags: NSEvent.ModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.command) { result |= UInt32(cmdKey) }
        if flags.contains(.shift) { result |= UInt32(shiftKey) }
        if flags.contains(.option) { result |= UInt32(optionKey) }
        if flags.contains(.control) { result |= UInt32(controlKey) }
        return result
    }

    var displayString: String {
        var parts = ""
        if carbonModifiers & UInt32(controlKey) != 0 { parts += "⌃" }
        if carbonModifiers & UInt32(optionKey) != 0 { parts += "⌥" }
        if carbonModifiers & UInt32(shiftKey) != 0 { parts += "⇧" }
        if carbonModifiers & UInt32(cmdKey) != 0 { parts += "⌘" }
        parts += Self.keyLabel(for: keyCode)
        return parts
    }

    static func keyLabel(for keyCode: UInt32) -> String {
        switch Int(keyCode) {
        case kVK_ANSI_A: return "A"
        case kVK_ANSI_B: return "B"
        case kVK_ANSI_C: return "C"
        case kVK_ANSI_D: return "D"
        case kVK_ANSI_E: return "E"
        case kVK_ANSI_F: return "F"
        case kVK_ANSI_G: return "G"
        case kVK_ANSI_H: return "H"
        case kVK_ANSI_I: return "I"
        case kVK_ANSI_J: return "J"
        case kVK_ANSI_K: return "K"
        case kVK_ANSI_L: return "L"
        case kVK_ANSI_M: return "M"
        case kVK_ANSI_N: return "N"
        case kVK_ANSI_O: return "O"
        case kVK_ANSI_P: return "P"
        case kVK_ANSI_Q: return "Q"
        case kVK_ANSI_R: return "R"
        case kVK_ANSI_S: return "S"
        case kVK_ANSI_T: return "T"
        case kVK_ANSI_U: return "U"
        case kVK_ANSI_V: return "V"
        case kVK_ANSI_W: return "W"
        case kVK_ANSI_X: return "X"
        case kVK_ANSI_Y: return "Y"
        case kVK_ANSI_Z: return "Z"
        case kVK_ANSI_0: return "0"
        case kVK_ANSI_1: return "1"
        case kVK_ANSI_2: return "2"
        case kVK_ANSI_3: return "3"
        case kVK_ANSI_4: return "4"
        case kVK_ANSI_5: return "5"
        case kVK_ANSI_6: return "6"
        case kVK_ANSI_7: return "7"
        case kVK_ANSI_8: return "8"
        case kVK_ANSI_9: return "9"
        case kVK_Space: return "Space"
        case kVK_Return: return "⏎"
        case kVK_Tab: return "⇥"
        case kVK_Delete: return "⌫"
        case kVK_Escape: return "⎋"
        case kVK_ANSI_Minus: return "-"
        case kVK_ANSI_Equal: return "="
        case kVK_ANSI_LeftBracket: return "["
        case kVK_ANSI_RightBracket: return "]"
        case kVK_ANSI_Semicolon: return ";"
        case kVK_ANSI_Quote: return "'"
        case kVK_ANSI_Comma: return ","
        case kVK_ANSI_Period: return "."
        case kVK_ANSI_Slash: return "/"
        case kVK_ANSI_Backslash: return "\\"
        case kVK_ANSI_Grave: return "`"
        default: return "#\(keyCode)"
        }
    }
}

/// Injectable registration backend so HotKeyManager can be unit-tested without touching Carbon.
struct HotKeyRegistrationBackend {
    var register: (UInt32, UInt32, UInt32) -> (OSStatus, EventHotKeyRef?)
    var unregister: (EventHotKeyRef) -> Void

    static let carbon = HotKeyRegistrationBackend(
        register: { keyCode, modifiers, idValue in
            let id = EventHotKeyID(signature: HotKeyManager.hotKeySignature, id: idValue)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(
                keyCode,
                modifiers,
                id,
                GetApplicationEventTarget(),
                0,
                &ref
            )
            return (status, ref)
        },
        unregister: { ref in
            UnregisterEventHotKey(ref)
        }
    )
}

/// Registers a global hotkey using Carbon RegisterEventHotKey (requires no Accessibility permission).
@MainActor
final class HotKeyManager: ObservableObject {
    static let shortcutKey = "airclipboard.hotkey.shortcut"
    static let enabledKey = "airclipboard.hotkey.enabled"
    static let broadcastShortcutKey = "airclipboard.hotkey.broadcastShortcut"
    static let broadcastEnabledKey = "airclipboard.hotkey.broadcastEnabled"
    fileprivate static let hotKeySignature: OSType = 0x4143484B // 'ACHK'
    static let hotKeyID: UInt32 = 1
    static let broadcastHotKeyID: UInt32 = 2

    @Published private(set) var shortcut: HotKeyShortcut
    @Published private(set) var isEnabled: Bool
    @Published private(set) var broadcastShortcut: HotKeyShortcut
    @Published private(set) var isBroadcastEnabled: Bool
    @Published private(set) var shortcutRegistrationError: String?
    @Published private(set) var broadcastRegistrationError: String?

    var onTrigger: (() -> Void)?
    var onBroadcastTrigger: (() -> Void)?

    private let userDefaults: UserDefaults
    private let shouldRegisterSystemHotKey: Bool
    private let backend: HotKeyRegistrationBackend
    private(set) var isSuspended = false
    private var hotKeyRef: EventHotKeyRef?
    private var broadcastHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?

    init(
        userDefaults: UserDefaults = .standard,
        registerSystemHotKey: Bool = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil,
        backend: HotKeyRegistrationBackend = .carbon
    ) {
        self.userDefaults = userDefaults
        self.shouldRegisterSystemHotKey = registerSystemHotKey
        self.backend = backend

        if let data = userDefaults.data(forKey: Self.shortcutKey),
           let decoded = try? JSONDecoder().decode(HotKeyShortcut.self, from: data) {
            self.shortcut = decoded
        } else {
            self.shortcut = .defaultShortcut
        }

        if userDefaults.object(forKey: Self.enabledKey) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = userDefaults.bool(forKey: Self.enabledKey)
        }

        if let data = userDefaults.data(forKey: Self.broadcastShortcutKey),
           let decoded = try? JSONDecoder().decode(HotKeyShortcut.self, from: data) {
            self.broadcastShortcut = decoded
        } else {
            self.broadcastShortcut = .defaultBroadcastShortcut
        }

        if userDefaults.object(forKey: Self.broadcastEnabledKey) == nil {
            self.isBroadcastEnabled = true
        } else {
            self.isBroadcastEnabled = userDefaults.bool(forKey: Self.broadcastEnabledKey)
        }

        if registerSystemHotKey {
            installHandler()
            reregisterAll()
        }
    }

    deinit {
        if let ref = hotKeyRef {
            backend.unregister(ref)
        }
        if let ref = broadcastHotKeyRef {
            backend.unregister(ref)
        }
        if let handler = eventHandlerRef {
            RemoveEventHandler(handler)
        }
    }

    func updateShortcut(_ newShortcut: HotKeyShortcut) {
        shortcut = newShortcut
        if let data = try? JSONEncoder().encode(newShortcut) {
            userDefaults.set(data, forKey: Self.shortcutKey)
        }
        reregisterAll()
    }

    func resetToDefault() {
        updateShortcut(.defaultShortcut)
    }

    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        userDefaults.set(enabled, forKey: Self.enabledKey)
        reregisterAll()
    }

    func updateBroadcastShortcut(_ newShortcut: HotKeyShortcut) {
        broadcastShortcut = newShortcut
        if let data = try? JSONEncoder().encode(newShortcut) {
            userDefaults.set(data, forKey: Self.broadcastShortcutKey)
        }
        reregisterAll()
    }

    func resetBroadcastToDefault() {
        updateBroadcastShortcut(.defaultBroadcastShortcut)
    }

    func setBroadcastEnabled(_ enabled: Bool) {
        isBroadcastEnabled = enabled
        userDefaults.set(enabled, forKey: Self.broadcastEnabledKey)
        reregisterAll()
    }

    /// Temporarily unregisters active hotkeys while the user is recording a new shortcut.
    func setSuspended(_ suspended: Bool) {
        guard isSuspended != suspended else { return }
        isSuspended = suspended
        guard shouldRegisterSystemHotKey else { return }
        if suspended {
            unregisterAll()
        } else {
            reregisterAll()
        }
    }

    private func unregisterAll() {
        if let ref = hotKeyRef {
            backend.unregister(ref)
            hotKeyRef = nil
        }
        if let ref = broadcastHotKeyRef {
            backend.unregister(ref)
            broadcastHotKeyRef = nil
        }
    }

    private func reregisterAll() {
        guard shouldRegisterSystemHotKey else {
            shortcutRegistrationError = nil
            broadcastRegistrationError = nil
            return
        }
        unregisterAll()
        guard !isSuspended else { return }

        shortcutRegistrationError = nil
        broadcastRegistrationError = nil

        if isEnabled {
            let (status, ref) = backend.register(shortcut.keyCode, shortcut.carbonModifiers, Self.hotKeyID)
            if status == noErr {
                hotKeyRef = ref
            } else {
                shortcutRegistrationError = String(
                    localized: "\(shortcut.displayString) is already in use by macOS or another app."
                )
            }
        }

        if isBroadcastEnabled {
            if isEnabled && broadcastShortcut == shortcut {
                broadcastRegistrationError = String(
                    localized: "\(broadcastShortcut.displayString) conflicts with the History Panel shortcut."
                )
                return
            }
            let (status, ref) = backend.register(
                broadcastShortcut.keyCode,
                broadcastShortcut.carbonModifiers,
                Self.broadcastHotKeyID
            )
            if status == noErr {
                broadcastHotKeyRef = ref
            } else {
                broadcastRegistrationError = String(
                    localized: "\(broadcastShortcut.displayString) is already in use by macOS or another app."
                )
            }
        }
    }

    private func installHandler() {
        var eventSpec = EventTypeSpec(
            eventClass: OSType(kEventClassKeyboard),
            eventKind: UInt32(kEventHotKeyPressed)
        )
        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(
            GetApplicationEventTarget(),
            { _, event, userData -> OSStatus in
                guard let userData, let event else { return OSStatus(eventNotHandledErr) }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr,
                      hotKeyID.signature == HotKeyManager.hotKeySignature else {
                    return OSStatus(eventNotHandledErr)
                }
                let manager = Unmanaged<HotKeyManager>.fromOpaque(userData).takeUnretainedValue()
                if hotKeyID.id == HotKeyManager.hotKeyID {
                    Task { @MainActor in manager.onTrigger?() }
                    return noErr
                } else if hotKeyID.id == HotKeyManager.broadcastHotKeyID {
                    Task { @MainActor in manager.onBroadcastTrigger?() }
                    return noErr
                }
                return OSStatus(eventNotHandledErr)
            },
            1,
            &eventSpec,
            selfPtr,
            &eventHandlerRef
        )
    }
}
