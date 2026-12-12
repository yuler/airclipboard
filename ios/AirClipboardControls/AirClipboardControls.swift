import AppIntents
import SwiftUI
import WidgetKit

@main
struct AirClipboardControlsBundle: WidgetBundle {
    var body: some Widget {
        PushControl()
        PullControl()
    }
}

struct PushControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dev.yuler.airclipboard.ios.push") {
            ControlWidgetButton(action: PushControlIntent()) {
                Label("Push Clipboard", systemImage: "arrow.up.doc.on.clipboard")
            }
        }
        .displayName("Push Clipboard")
        .description("Send the clipboard to your computers.")
    }
}

struct PullControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "dev.yuler.airclipboard.ios.pull") {
            ControlWidgetButton(action: PullControlIntent()) {
                Label("Pull Clipboard", systemImage: "arrow.down.doc")
            }
        }
        .displayName("Pull Clipboard")
        .description("Copy the newest clipboard from your computers.")
    }
}
