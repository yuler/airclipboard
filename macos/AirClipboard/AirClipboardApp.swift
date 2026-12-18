import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let history: ClipboardHistoryStore
    let hotKey: HotKeyManager
    let model: AppModel
    let updater: AppUpdater

    private var statusBarController: StatusBarController?
    private var historyPanelController: HistoryPanelController?
    private var broadcastHUDController: BroadcastHUDController?
    private var settingsWindow: NSWindow?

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
            }
        )
        self.historyPanelController = panelController

        hotKey.onTrigger = { [weak self] in
            self?.statusBarController?.closePopover()
            self?.historyPanelController?.toggle()
        }
        hotKey.onBroadcastTrigger = { [weak self] in
            self?.model.broadcast(showHUD: true)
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
        let window: NSWindow
        if let existing = settingsWindow {
            window = existing
        } else {
            let view = SettingsView(model: model, updater: updater, history: history, hotKey: hotKey)
            let hosting = NSHostingController(rootView: view)
            let created = NSWindow(contentViewController: hosting)
            created.title = String(localized: "AirClipboard Settings")
            created.styleMask = [.titled, .closable]
            created.isReleasedWhenClosed = false
            created.center()
            settingsWindow = created
            window = created
        }

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}

@main
struct AirClipboardApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(
                model: appDelegate.model,
                updater: appDelegate.updater,
                history: appDelegate.history,
                hotKey: appDelegate.hotKey
            )
        }
    }
}
