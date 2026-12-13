import SwiftUI

@main
struct AirClipboardApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var updater = AppUpdater()

    var body: some Scene {
        MenuBarExtra {
            PopoverView(model: model, updater: updater)
        } label: {
            Image(systemName: model.paused ? "paperclip.badge.ellipsis" : "paperclip")
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView(model: model, updater: updater)
        }
    }
}
