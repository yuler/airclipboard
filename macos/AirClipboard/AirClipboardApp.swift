import AppKit
import Carbon.HIToolbox
import SwiftUI

enum SettingsWindowFrameStore {
    static let originXKey = "airclipboard.settings.window.originX"
    static let originYKey = "airclipboard.settings.window.originY"

    static func save(origin: NSPoint, to defaults: UserDefaults = .standard) {
        defaults.set(Double(origin.x), forKey: originXKey)
        defaults.set(Double(origin.y), forKey: originYKey)
    }

    static func loadOrigin(from defaults: UserDefaults = .standard) -> NSPoint? {
        guard defaults.object(forKey: originXKey) != nil,
              defaults.object(forKey: originYKey) != nil else {
            return nil
        }
        return NSPoint(
            x: defaults.double(forKey: originXKey),
            y: defaults.double(forKey: originYKey)
        )
    }

    static func resolvedOrigin(
        windowSize: NSSize,
        savedOrigin: NSPoint?,
        visibleScreens: [NSRect],
        activeScreenVisibleFrame: NSRect?
    ) -> NSPoint? {
        if let saved = savedOrigin {
            let candidate = NSRect(origin: saved, size: windowSize)
            if visibleScreens.contains(where: { screen in
                let overlap = candidate.intersection(screen)
                return !overlap.isNull && overlap.width >= 80 && overlap.height >= 40
            }) {
                return saved
            }
        }
        guard let active = activeScreenVisibleFrame else { return nil }
        return NSPoint(
            x: round(active.midX - windowSize.width / 2),
            y: round(active.midY - windowSize.height / 2)
        )
    }
}

private final class SettingsWindow: NSWindow {
    var onCloseShortcut: (() -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags == .command, Int(event.keyCode) == kVK_ANSI_W {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        if onCloseShortcut?() ?? true {
            performClose(sender)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let history: ClipboardHistoryStore
    let hotKey: HotKeyManager
    let model: AppModel
    let updater: AppUpdater

    private var statusBarController: StatusBarController?
    private var historyPanelController: HistoryPanelController?
    private var broadcastHUDController: BroadcastHUDController?
    private var settingsWindow: SettingsWindow?

    override init() {
        let underTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        let historyStore = ClipboardHistoryStore(startMonitoring: !underTest)
        let hotKeyManager = HotKeyManager(registerSystemHotKey: !underTest)
        self.history = historyStore
        self.hotKey = hotKeyManager
        self.model = AppModel(history: historyStore)
        self.updater = AppUpdater()
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }

        let hudController = BroadcastHUDController()
        self.broadcastHUDController = hudController
        model.onBroadcastFeedback = { [weak self] feedback in
            self?.broadcastHUDController?.show(feedback)
        }

        let panelController = HistoryPanelController(
            store: history,
            model: model,
            onBroadcast: { [weak self] item in
                guard let self else {
                    return .failure(NSError(domain: "AirClipboard", code: 0))
                }
                return await self.model.broadcastHistoryItem(item, store: self.history)
            },
            onWriteItem: { [weak self] item in
                guard let self, let remoteID = item.remoteID else { return false }
                return await self.model.writeRecentAndWait(id: remoteID)
            },
            onPreviewItem: { [weak self] item in
                guard let self else { return }
                await self.model.openHistoryItemInPreview(item, store: self.history)
            },
            onSaveItem: { [weak self] item in
                guard let self else { return }
                guard let remoteID = item.remoteID else {
                    // Local-only history items have no daemon record; save from the local store.
                    await self.model.saveLocalHistoryItemToDownloads(item, store: self.history)
                    return
                }
                await self.model.saveImageToDownloads(
                    id: remoteID,
                    filename: item.filename,
                    mime: item.mime,
                    savedPath: item.imagePath
                )
            },
            onSaveItemAs: { [weak self] item in
                guard let self else { return }
                guard let remoteID = item.remoteID else {
                    await self.model.saveLocalHistoryItemWithPanel(item, store: self.history)
                    return
                }
                await self.model.saveImageWithPanel(
                    id: remoteID,
                    filename: item.filename,
                    mime: item.mime,
                    savedPath: item.imagePath
                )
            },
            onDelete: { [weak self] item in
                guard let self else { return }
                if let remoteID = item.remoteID {
                    self.history.removeMatchingLocalCopy(for: item)
                    self.model.deleteRecent(id: remoteID)
                } else {
                    self.history.delete(id: item.id)
                }
            },
            onFeedback: { [weak self] feedback in
                self?.broadcastHUDController?.show(feedback)
            },
            onOpenSettings: { [weak self] in
                self?.openSettings()
            }
        )
        self.historyPanelController = panelController

        hotKey.onTrigger = { [weak self] in
            self?.statusBarController?.closePopover()
            self?.historyPanelController?.toggle()
        }
        hotKey.onBroadcastTrigger = { [weak self] in
            guard let self else { return }
            if let panel = self.historyPanelController, panel.isVisible {
                panel.broadcastSelectedItem()
            } else {
                self.model.broadcast(showHUD: true)
            }
        }

        statusBarController = StatusBarController(
            model: model,
            history: history,
            updater: updater,
            hotKey: hotKey,
            onOpenSettings: { [weak self] in self?.openSettings() },
            onToggleHistory: { [weak self] in self?.historyPanelController?.toggle() }
        )
    }

    func openSettings() {
        let window: SettingsWindow
        if let existing = settingsWindow {
            window = existing
        } else {
            let view = SettingsView(model: model, updater: updater, history: history, hotKey: hotKey)
            let hosting = NSHostingController(rootView: view)
            let created = SettingsWindow(contentViewController: hosting)
            created.title = AppIdentity.isDevBuild
                ? "\(AppIdentity.appName) Settings"
                : String(localized: "AirClipboard Settings")
            created.styleMask = [.titled, .closable]
            created.isReleasedWhenClosed = false
            created.delegate = self
            created.onCloseShortcut = { [weak self] in
                guard let self else { return true }
                return !self.hotKey.isSuspended
            }
            positionSettingsWindow(created)
            settingsWindow = created
            window = created
        }

        if !window.isVisible {
            positionSettingsWindow(window)
        }

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func positionSettingsWindow(_ window: NSWindow) {
        let mouse = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        let origin = SettingsWindowFrameStore.resolvedOrigin(
            windowSize: window.frame.size,
            savedOrigin: SettingsWindowFrameStore.loadOrigin(),
            visibleScreens: NSScreen.screens.map(\.visibleFrame),
            activeScreenVisibleFrame: activeScreen?.visibleFrame
        )
        if let origin {
            window.setFrameOrigin(origin)
        } else {
            window.center()
        }
    }

    func windowDidMove(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        SettingsWindowFrameStore.save(origin: window.frame.origin)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = notification.object as? NSWindow, window === settingsWindow else { return }
        SettingsWindowFrameStore.save(origin: window.frame.origin)
    }
}

@main
struct AirClipboardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button(String(localized: "Settings…")) {
                    appDelegate.openSettings()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}
