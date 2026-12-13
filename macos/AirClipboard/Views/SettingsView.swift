import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: AppUpdater

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Settings").font(.subheadline.bold())
                Spacer()
                Button("← Back") { model.screen = .main }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(
                String(localized: "Launch at login"),
                isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.small)

            if updater.isEnabled {
                Toggle(String(localized: "Check for updates automatically"), isOn: $updater.automaticallyChecks)
                    .toggleStyle(.switch)
                    .controlSize(.small)
                Button("Check for Updates…") { updater.checkForUpdates() }
                    .controlSize(.small)
                    .disabled(!updater.canCheck)
            }

            if model.loginItemRequiresApproval {
                Text("Allow AirClipboard in System Settings › General › Login Items.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let err = model.loginItemError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let st = model.status {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    if !st.deviceName.isEmpty {
                        HStack {
                            Text("Device").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Text(st.deviceName).font(.caption)
                        }
                    }
                    HStack {
                        Text("Daemon").font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(st.daemonVersion).font(.caption.monospaced())
                    }
                }
            }
        }
        .onAppear {
            model.refreshLoginItem()
        }
    }
}
