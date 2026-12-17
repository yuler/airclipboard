import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

@MainActor
final class HistoryPanelState: ObservableObject {
    @Published var query = ""
    @Published var filter: HistoryFilter = .all
    @Published var selectedIndex = 0
    @Published var focusToken = 0
    @Published var toastMessage: String?
    @Published var toastIsError = false
    @Published var broadcastingItemID: UUID?
}

private final class FloatingHistoryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class HistoryPanelController: NSObject, NSWindowDelegate {
    private let store: ClipboardHistoryStore
    private let model: AppModel
    private let onBroadcast: ((HistoryItem) async -> Result<String, Error>)?
    private let onDelete: ((HistoryItem) -> Void)?
    private let state = HistoryPanelState()
    private var panel: FloatingHistoryPanel?
    private var previousApp: NSRunningApplication?
    private var keyMonitor: Any?
    private var toastClearTask: Task<Void, Never>?

    var isVisible: Bool { panel?.isVisible ?? false }

    init(
        store: ClipboardHistoryStore,
        model: AppModel,
        onBroadcast: ((HistoryItem) async -> Result<String, Error>)? = nil,
        onDelete: ((HistoryItem) -> Void)? = nil
    ) {
        self.store = store
        self.model = model
        self.onBroadcast = onBroadcast
        self.onDelete = onDelete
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
        state.toastMessage = nil
        state.focusToken += 1

        // Pick up any latest clipboard copy immediately when opening the panel.
        store.pollPasteboard()

        let panel = ensurePanel()
        position(panel)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func close() {
        removeKeyMonitor()
        panel?.orderOut(nil)
    }

    func select(_ item: HistoryItem) {
        let targetApp = previousApp
        store.writeToPasteboard(item)
        if item.kind == .text {
            store.record(text: item.text, source: item.source, isLocal: item.isLocal)
        }
        close()

        targetApp?.activate(options: [])

        if store.autoPasteEnabled && AXIsProcessTrusted() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                Self.synthesizePaste()
            }
        }
    }

    func broadcast(_ item: HistoryItem) {
        guard let onBroadcast, state.broadcastingItemID == nil else { return }
        guard item.kind != .file else { return }
        state.broadcastingItemID = item.id
        Task { @MainActor [weak self] in
            guard let self else { return }
            let result = await onBroadcast(item)
            self.state.broadcastingItemID = nil
            switch result {
            case .success(let message):
                self.showToast(message, isError: false)
            case .failure(let error):
                self.showToast(error.localizedDescription, isError: true)
            }
        }
    }

    private func deleteItem(_ item: HistoryItem) {
        if let handler = onDelete {
            handler(item)
        } else {
            store.delete(id: item.id)
        }
    }

    private func showToast(_ message: String, isError: Bool) {
        toastClearTask?.cancel()
        state.toastMessage = message
        state.toastIsError = isError
        toastClearTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_600_000_000)
            guard !Task.isCancelled else { return }
            self?.state.toastMessage = nil
        }
    }

    // MARK: NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    // MARK: Private

    private func ensurePanel() -> FloatingHistoryPanel {
        if let panel { return panel }

        let size = NSSize(width: 740, height: 480)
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
            model: model,
            onSelect: { [weak self] item in self?.select(item) },
            onBroadcast: { [weak self] item in self?.broadcast(item) },
            onDelete: { [weak self] item in self?.deleteItem(item) },
            onSwitchGroup: { [weak self] groupID in
                self?.model.switchGroup(id: groupID)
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
        let y = visible.midY - size.height / 2 + visible.height * 0.06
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
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let filtered = store.filteredItems(matching: state.query, filter: state.filter)

        if flags == .command {
            switch Int(event.keyCode) {
            case kVK_Return, kVK_ANSI_KeypadEnter, kVK_ANSI_B:
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                broadcast(filtered[state.selectedIndex])
                return true
            case kVK_ANSI_1:
                state.filter = .all
                return true
            case kVK_ANSI_2:
                state.filter = .local
                return true
            case kVK_ANSI_3:
                state.filter = .group
                return true
            case kVK_Delete, kVK_ForwardDelete:
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                deleteItem(filtered[state.selectedIndex])
                return true
            default:
                break
            }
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
            select(filtered[state.selectedIndex])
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
