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
    @Published var previousAppName: String?
    @Published var isActionsMenuOpen = false
    @Published var actionsQuery = ""
    @Published var selectedActionIndex = 0
}

internal final class FloatingHistoryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class HistoryPanelController: NSObject, NSWindowDelegate {
    internal let store: ClipboardHistoryStore
    internal let model: AppModel
    private let onBroadcast: ((HistoryItem) async -> Result<String, Error>)?
    private let onWriteItem: ((HistoryItem) async -> Bool)?
    private let onPreviewItem: ((HistoryItem) async -> Void)?
    private let onSaveItem: ((HistoryItem) async -> Void)?
    private let onSaveItemAs: ((HistoryItem) async -> Void)?
    private let onDelete: ((HistoryItem) -> Void)?
    private let onFeedback: ((BroadcastFeedback) -> Void)?
    internal let onOpenSettings: (() -> Void)?
    internal let state = HistoryPanelState()
    internal var panel: FloatingHistoryPanel?
    private var previousApp: NSRunningApplication?
    private var keyMonitor: Any?
    private var toastClearTask: Task<Void, Never>?
    private var suppressResignClose = false

    var isVisible: Bool { panel?.isVisible ?? false }

    init(
        store: ClipboardHistoryStore,
        model: AppModel,
        onBroadcast: ((HistoryItem) async -> Result<String, Error>)? = nil,
        onWriteItem: ((HistoryItem) async -> Bool)? = nil,
        onPreviewItem: ((HistoryItem) async -> Void)? = nil,
        onSaveItem: ((HistoryItem) async -> Void)? = nil,
        onSaveItemAs: ((HistoryItem) async -> Void)? = nil,
        onDelete: ((HistoryItem) -> Void)? = nil,
        onFeedback: ((BroadcastFeedback) -> Void)? = nil,
        onOpenSettings: (() -> Void)? = nil
    ) {
        self.store = store
        self.model = model
        self.onBroadcast = onBroadcast
        self.onWriteItem = onWriteItem
        self.onPreviewItem = onPreviewItem
        self.onSaveItem = onSaveItem
        self.onSaveItemAs = onSaveItemAs
        self.onDelete = onDelete
        self.onFeedback = onFeedback
        self.onOpenSettings = onOpenSettings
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
            state.previousAppName = front?.localizedName
        }

        state.query = ""
        state.selectedIndex = 0
        state.toastMessage = nil
        state.isActionsMenuOpen = false
        state.actionsQuery = ""
        state.selectedActionIndex = 0
        state.focusToken += 1

        // Pick up any latest clipboard copy immediately when opening the panel.
        store.pollPasteboard()

        let panel = ensurePanel()
        position(panel)
        panel.makeKeyAndOrderFront(nil)
        installKeyMonitor()
    }

    func close() {
        state.isActionsMenuOpen = false
        state.actionsQuery = ""
        state.selectedActionIndex = 0
        removeKeyMonitor()
        panel?.orderOut(nil)
    }

    func select(_ item: HistoryItem, paste: Bool = true, keepOpen: Bool = false) {
        let targetApp = previousApp
        if !keepOpen {
            close()
        } else {
            state.isActionsMenuOpen = false
            state.actionsQuery = ""
            state.selectedActionIndex = 0
        }

        Task { @MainActor [weak self] in
            guard let self else { return }
            let wrote = await self.writeItemToPasteboard(item)
            if !wrote {
                let message = String(localized: "Item data is no longer available.")
                if keepOpen {
                    self.showToast(message, isError: true)
                } else {
                    self.onFeedback?(BroadcastFeedback(
                        succeeded: false,
                        title: String(localized: "Copy failed"),
                        detail: message
                    ))
                }
                return
            }

            if paste {
                if keepOpen {
                    self.suppressResignClose = true
                }
                targetApp?.activate(options: [])
                if self.store.autoPasteEnabled && AXIsProcessTrusted() {
                    try? await Task.sleep(nanoseconds: 50_000_000)
                    Self.synthesizePaste()
                }
                if keepOpen {
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    self.panel?.makeKeyAndOrderFront(nil)
                    self.suppressResignClose = false
                    self.showToast(String(localized: "Pasted"), isError: false)
                }
            } else {
                let title = item.isImage
                    ? String(localized: "Image copied")
                    : (item.isFile ? String(localized: "File copied") : String(localized: "Copied to clipboard"))
                if keepOpen {
                    self.showToast(title, isError: false)
                } else {
                    self.onFeedback?(BroadcastFeedback(succeeded: true, title: title))
                }
            }
        }
    }

    private func writeItemToPasteboard(_ item: HistoryItem) async -> Bool {
        var wrote = false
        if let onWriteItem, item.remoteID != nil {
            wrote = await onWriteItem(item)
        }
        if !wrote {
            store.writeToPasteboard(item)
            switch item.kind {
            case .text:
                wrote = !item.text.isEmpty
            case .image:
                wrote = store.imageData(for: item) != nil
            case .file:
                wrote = item.imagePath.map { FileManager.default.fileExists(atPath: $0) } ?? false
            }
        }
        return wrote
    }

    func preview(_ item: HistoryItem) {
        guard item.isImage || item.isFile else { return }
        if item.isFile {
            if item.sourceFileMissing {
                showToast(String(localized: "Original file was moved or deleted."), isError: true)
                return
            }
            if item.needsLANDownload {
                showToast(String(localized: "Download the file over LAN first."), isError: true)
                return
            }
        }
        close()
        Task { @MainActor [weak self] in
            await self?.onPreviewItem?(item)
        }
    }

    func revealInFinder(_ item: HistoryItem) {
        guard item.isFile, let path = item.imagePath, !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else {
            showToast(String(localized: "File is not available locally."), isError: true)
            return
        }
        close()
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    func downloadLAN(_ item: HistoryItem) {
        guard item.needsLANDownload, let remoteID = item.remoteID else { return }
        showToast(String(localized: "Downloading over LAN…"), isError: false)
        Task { @MainActor [weak self] in
            guard let self else { return }
            let res = await self.model.downloadRecentFile(id: remoteID)
            switch res {
            case .success:
                self.showToast(String(localized: "Downloaded"), isError: false)
            case .failure(let err):
                self.showToast(AppModel.errorMessage(err), isError: true)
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

    func broadcastSelectedItem() {
        if state.isActionsMenuOpen {
            state.isActionsMenuOpen = false
            state.actionsQuery = ""
            state.selectedActionIndex = 0
        }
        let filtered = store.filteredItems(matching: state.query, filter: state.filter)
        guard filtered.indices.contains(state.selectedIndex) else { return }
        broadcast(filtered[state.selectedIndex])
    }

    func broadcast(_ item: HistoryItem) {
        guard let onBroadcast, state.broadcastingItemID == nil else { return }
        if item.isFile {
            if item.isOversizedForBroadcast {
                showToast(String(localized: "Files over 1 GB stay local and cannot be broadcast."), isError: true)
                return
            }
            if item.sourceFileMissing {
                showToast(String(localized: "Original file was moved or deleted."), isError: true)
                return
            }
            if item.needsLANDownload {
                showToast(String(localized: "Download the file over LAN first."), isError: true)
                return
            }
        }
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

    internal func deleteItem(_ item: HistoryItem) {
        let remaining = max(
            0,
            store.filteredItems(matching: state.query, filter: state.filter).count - 1
        )
        if let handler = onDelete {
            handler(item)
        } else {
            store.delete(id: item.id)
        }
        if state.selectedIndex >= remaining {
            state.selectedIndex = max(0, remaining - 1)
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
        guard !suppressResignClose else { return }
        close()
    }

    // MARK: Private

    private func ensurePanel() -> FloatingHistoryPanel {
        if let panel { return panel }

        let size = NSSize(width: 780, height: 520)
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
            onSelect: { [weak self] item in self?.select(item, paste: true) },
            onBroadcast: { [weak self] item in self?.broadcast(item) },
            onCopyOnly: { [weak self] item in self?.select(item, paste: false) },
            onPasteAndKeepOpen: { [weak self] item in self?.select(item, paste: true, keepOpen: true) },
            onDownloadLAN: { [weak self] item in self?.downloadLAN(item) },
            onPreview: { [weak self] item in self?.preview(item) },
            onRevealInFinder: { [weak self] item in self?.revealInFinder(item) },
            onSave: { [weak self] item in self?.save(item, saveAs: false) },
            onSaveAs: { [weak self] item in self?.save(item, saveAs: true) },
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

    // Keyboard handling & action dispatch live in HistoryPanelController+Keys.swift.
}
