import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class HistoryPanelState: ObservableObject {
    @Published var query = ""
    @Published var selectedIndex = 0
    @Published var focusToken = 0
}

private final class FloatingHistoryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class HistoryPanelController: NSObject, NSWindowDelegate {
    private let store: ClipboardHistoryStore
    private let onWriteItem: ((HistoryItem) async -> Bool)?
    private let onSaveItem: ((HistoryItem) async -> Void)?
    private let onSaveItemAs: ((HistoryItem) async -> Void)?
    private let onDelete: ((HistoryItem) -> Void)?
    private let onFeedback: ((BroadcastFeedback) -> Void)?
    private let state = HistoryPanelState()
    private var panel: FloatingHistoryPanel?
    private var previousApp: NSRunningApplication?
    private var keyMonitor: Any?

    var isVisible: Bool { panel?.isVisible ?? false }

    init(
        store: ClipboardHistoryStore,
        onWriteItem: ((HistoryItem) async -> Bool)? = nil,
        onSaveItem: ((HistoryItem) async -> Void)? = nil,
        onSaveItemAs: ((HistoryItem) async -> Void)? = nil,
        onDelete: ((HistoryItem) -> Void)? = nil,
        onFeedback: ((BroadcastFeedback) -> Void)? = nil
    ) {
        self.store = store
        self.onWriteItem = onWriteItem
        self.onSaveItem = onSaveItem
        self.onSaveItemAs = onSaveItemAs
        self.onDelete = onDelete
        self.onFeedback = onFeedback
        super.init()
    }

    func toggle() {
        if isVisible {
            close()
        } else {
            show()
        }
    }

    func show() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousApp = front
        }

        state.query = ""
        state.selectedIndex = 0
        state.focusToken += 1

        let panel = ensurePanel()
        position(panel)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func close() {
        removeKeyMonitor()
        panel?.orderOut(nil)
    }

    func select(_ item: HistoryItem, paste: Bool = true) {
        let targetApp = previousApp
        close()

        Task { @MainActor [weak self] in
            guard let self else { return }
            var wrote = false
            if let onWriteItem = self.onWriteItem, item.remoteID != nil {
                wrote = await onWriteItem(item)
            }
            if !wrote && !item.isImage && !item.isFile {
                self.store.writeToPasteboard(item.text)
                wrote = true
            }
            if !wrote {
                self.onFeedback?(BroadcastFeedback(
                    succeeded: false,
                    title: String(localized: "Copy failed"),
                    detail: String(localized: "Item data is no longer available.")
                ))
                return
            }

            if paste {
                targetApp?.activate(options: [])
                if self.store.autoPasteEnabled && AXIsProcessTrusted() {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    Self.synthesizePaste()
                }
            } else {
                self.onFeedback?(BroadcastFeedback(
                    succeeded: true,
                    title: item.isImage ? String(localized: "Image copied") : String(localized: "Copied to clipboard")
                ))
            }
        }
    }

    func save(_ item: HistoryItem, saveAs: Bool) {
        guard item.isImage || item.isFile else { return }
        close()
        Task { @MainActor [weak self] in
            if saveAs {
                await self?.onSaveItemAs?(item)
            } else {
                await self?.onSaveItem?(item)
            }
        }
    }

    private func deleteItem(_ item: HistoryItem, remainingCount: Int) {
        if let handler = onDelete {
            handler(item)
        } else {
            store.delete(id: item.id)
        }
        if state.selectedIndex >= remainingCount {
            state.selectedIndex = max(0, remainingCount - 1)
        }
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    // MARK: Private

    private func ensurePanel() -> FloatingHistoryPanel {
        if let panel { return panel }

        let size = NSSize(width: 480, height: 420)
        let panel = FloatingHistoryPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.delegate = self

        let view = HistoryPanelView(
            store: store,
            state: state,
            onSelect: { [weak self] item in self?.select(item, paste: true) },
            onCopyOnly: { [weak self] item in self?.select(item, paste: false) },
            onSave: { [weak self] item in self?.save(item, saveAs: false) },
            onSaveAs: { [weak self] item in self?.save(item, saveAs: true) },
            onDelete: { [weak self] item in
                guard let self else { return }
                let remaining = max(0, self.store.filteredItems(matching: self.state.query).count - 1)
                self.deleteItem(item, remainingCount: remaining)
            },
            onClose: { [weak self] in self?.close() }
        )
        let hosting = NSHostingView(rootView: view)
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hosting

        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.midY - size.height / 2 + visible.height * 0.08
        panel.setFrameOrigin(NSPoint(x: round(x), y: round(y)))
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isVisible else { return event }
            return self.handleKeyDown(event) ? nil : event
        }
    }

    private func removeKeyMonitor() {
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        let filtered = store.filteredItems(matching: state.query)
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if mods == [.command] {
            switch Int(event.keyCode) {
            case kVK_ANSI_C:
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                select(filtered[state.selectedIndex], paste: false)
                return true
            case kVK_ANSI_S:
                guard filtered.indices.contains(state.selectedIndex) else { return false }
                let item = filtered[state.selectedIndex]
                guard item.isImage || item.isFile else { return false }
                save(item, saveAs: false)
                return true
            case kVK_Delete, kVK_ForwardDelete:
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                deleteItem(filtered[state.selectedIndex], remainingCount: filtered.count - 1)
                return true
            default:
                return false
            }
        }

        if mods == [.command, .shift], Int(event.keyCode) == kVK_ANSI_S {
            guard filtered.indices.contains(state.selectedIndex) else { return false }
            let item = filtered[state.selectedIndex]
            guard item.isImage || item.isFile else { return false }
            save(item, saveAs: true)
            return true
        }

        switch Int(event.keyCode) {
        case kVK_Escape:
            close()
            return true
        case kVK_DownArrow:
            guard !filtered.isEmpty else { return true }
            state.selectedIndex = min(state.selectedIndex + 1, filtered.count - 1)
            return true
        case kVK_UpArrow:
            guard !filtered.isEmpty else { return true }
            state.selectedIndex = max(state.selectedIndex - 1, 0)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard filtered.indices.contains(state.selectedIndex) else { return true }
            select(filtered[state.selectedIndex], paste: true)
            return true
        default:
            return false
        }
    }

    private static func synthesizePaste() {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
