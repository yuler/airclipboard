import AppKit
import Carbon.HIToolbox
import SwiftUI

struct DaemonStatusBar: View {
    @ObservedObject var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(indicatorColor)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 1) {
                Text(statusTitle)
                    .font(.callout.weight(.medium))
                if let subtitle = statusSubtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer()

            if model.attachment == .attached {
                Button("Restart Daemon") {
                    Task { await model.startOrRestartDaemon() }
                }
                .controlSize(.small)
            } else {
                Button("Start Daemon") {
                    Task { await model.startOrRestartDaemon() }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(model.attachment == .connecting)
            }
        }
        .padding(.vertical, 2)
    }

    private var indicatorColor: Color {
        switch model.attachment {
        case .attached: return .green
        case .connecting: return .orange
        case .incompatible: return .yellow
        case .failed: return .red
        }
    }

    private var statusTitle: String {
        switch model.attachment {
        case .attached: return String(localized: "Daemon: Running")
        case .connecting: return String(localized: "Daemon: Connecting…")
        case .incompatible: return String(localized: "Daemon: Incompatible")
        case .failed: return String(localized: "Daemon: Stopped")
        }
    }

    private var statusSubtitle: String? {
        switch model.attachment {
        case .attached:
            return model.status.map { String(localized: "Version \($0.daemonVersion)") }
        case .connecting:
            return nil
        case .incompatible(let version):
            return String(localized: "Version \(version) does not match this app.")
        case .failed(let message):
            return message
        }
    }
}

struct HotKeyRecorderButton: View {
    let shortcut: HotKeyShortcut
    let isEnabled: Bool
    let onRecord: (HotKeyShortcut) -> Void
    var onRecordingChanged: ((Bool) -> Void)? = nil

    @State private var isRecording = false
    @State private var monitor: Any?

    var body: some View {
        Button {
            if isRecording {
                stopRecording()
            } else {
                startRecording()
            }
        } label: {
            Text(isRecording ? String(localized: "Press shortcut…") : shortcut.displayString)
                .font(.system(.callout, design: .monospaced))
                .frame(minWidth: 96)
        }
        .buttonStyle(.bordered)
        .tint(isRecording ? .accentColor : nil)
        .disabled(!isEnabled)
        .onDisappear { stopRecording() }
    }

    private func startRecording() {
        isRecording = true
        onRecordingChanged?(true)
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if Int(event.keyCode) == kVK_Escape {
                stopRecording()
                return nil
            }
            let modifiers = HotKeyShortcut.carbonModifiers(from: event.modifierFlags)
            guard modifiers != 0 else {
                return nil
            }
            let recorded = HotKeyShortcut(
                keyCode: UInt32(event.keyCode),
                carbonModifiers: modifiers
            )
            onRecord(recorded)
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        let wasRecording = isRecording
        isRecording = false
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
        if wasRecording {
            onRecordingChanged?(false)
        }
    }
}
