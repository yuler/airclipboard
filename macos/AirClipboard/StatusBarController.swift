import AppKit
import Combine
import SwiftUI

@MainActor
final class StatusBarController: NSObject {
    private let model: AppModel
    private let history: ClipboardHistoryStore
    private let updater: AppUpdater
    private let hotKey: HotKeyManager
    private let onOpenSettings: () -> Void
    private let onToggleHistory: () -> Void

    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private var cancellables: Set<AnyCancellable> = []

    init(
        model: AppModel,
        history: ClipboardHistoryStore,
        updater: AppUpdater,
        hotKey: HotKeyManager,
        onOpenSettings: @escaping () -> Void,
        onToggleHistory: @escaping () -> Void
    ) {
        self.model = model
        self.history = history
        self.updater = updater
        self.hotKey = hotKey
        self.onOpenSettings = onOpenSettings
        self.onToggleHistory = onToggleHistory

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        configurePopover()
        configureStatusButton()
        observeModelState()
    }

    func closePopover() {
        if popover.isShown {
            popover.performClose(nil)
        }
    }

    // MARK: Setup

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: PopoverView(
                model: model,
                history: history,
                updater: updater,
                hotKey: hotKey,
                onOpenSettings: { [weak self] in
                    self?.closePopover()
                    self?.onOpenSettings()
                },
                onOpenHistory: { [weak self] in
                    self?.closePopover()
                    self?.onToggleHistory()
                },
                onPreviewImage: { [weak self] item in
                    guard let self else { return }
                    self.closePopover()
                    Task { @MainActor [weak self] in
                        await self?.model.openImageInPreview(
                            id: item.id,
                            filename: item.filename,
                            mime: item.mime,
                            savedPath: item.savedPath
                        )
                    }
                }
            )
        )
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        updateStatusIcon()
    }

    private func observeModelState() {
        model.$status
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusIcon() }
            .store(in: &cancellables)

        model.$attachment
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusIcon() }
            .store(in: &cancellables)
    }

    private func updateStatusIcon() {
        guard let button = statusItem.button else { return }
        let assetName = model.paused ? "MenuBarIconPaused" : "MenuBarIcon"
        let image = NSImage(named: assetName)
            ?? NSImage(
                systemSymbolName: model.paused ? "paperclip.badge.ellipsis" : "paperclip",
                accessibilityDescription: "AirClipboard"
            )
        image?.isTemplate = true
        image?.accessibilityDescription = "AirClipboard"
        button.image = image

        let disconnected = model.attachment != .attached
        button.appearsDisabled = disconnected
        button.toolTip = disconnected
            ? String(localized: "AirClipboard (Daemon disconnected)")
            : (model.paused
                ? String(localized: "AirClipboard (Paused)")
                : String(localized: "AirClipboard"))
    }

    // MARK: Click Handling

    @objc private func handleStatusItemClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        let isRightClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

        if isRightClick {
            closePopover()
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }

    private func showContextMenu() {
        let menu = buildContextMenu()
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()

        if model.attachment != .attached {
            let startItem = NSMenuItem(
                title: String(localized: "Start Daemon"),
                action: #selector(startDaemonAction),
                keyEquivalent: ""
            )
            startItem.target = self
            menu.addItem(startItem)
        } else if model.status?.paired == true {
            let title = model.paused
                ? String(localized: "Resume Syncing")
                : String(localized: "Pause Syncing")
            let pauseItem = NSMenuItem(title: title, action: #selector(togglePauseAction), keyEquivalent: "")
            pauseItem.target = self
            menu.addItem(pauseItem)
        }

        let historyTitle: String
        if hotKey.isEnabled {
            historyTitle = String(localized: "Show Clipboard History (\(hotKey.shortcut.displayString))")
        } else {
            historyTitle = String(localized: "Show Clipboard History")
        }
        let historyItem = NSMenuItem(title: historyTitle, action: #selector(showHistoryAction), keyEquivalent: "")
        historyItem.target = self
        menu.addItem(historyItem)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(
            title: String(localized: "Settings…"),
            action: #selector(openSettingsAction),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        if updater.isEnabled {
            let updateItem = NSMenuItem(
                title: String(localized: "Check for Updates…"),
                action: #selector(checkUpdatesAction),
                keyEquivalent: ""
            )
            updateItem.target = self
            updateItem.isEnabled = updater.canCheck
            menu.addItem(updateItem)
        }

        menu.addItem(.separator())

        let stopQuitItem = NSMenuItem(
            title: String(localized: "Stop Syncing & Quit"),
            action: #selector(stopSyncingAndQuitAction),
            keyEquivalent: ""
        )
        stopQuitItem.target = self
        menu.addItem(stopQuitItem)

        let quitItem = NSMenuItem(
            title: String(localized: "Quit AirClipboard"),
            action: #selector(quitAction),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    // MARK: Menu Actions

    @objc private func startDaemonAction() {
        Task { await model.startOrRestartDaemon() }
    }

    @objc private func togglePauseAction() {
        model.togglePause()
    }

    @objc private func showHistoryAction() {
        onToggleHistory()
    }

    @objc private func openSettingsAction() {
        onOpenSettings()
    }

    @objc private func checkUpdatesAction() {
        updater.checkForUpdates()
    }

    @objc private func stopSyncingAndQuitAction() {
        model.stopSyncingAndQuit()
    }

    @objc private func quitAction() {
        model.quit()
    }
}
