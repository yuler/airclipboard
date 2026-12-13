import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: AppUpdater

    @State private var deviceName = ""
    @State private var directPort = "47890"
    @State private var relayURL = ""
    @State private var relayToken = ""
    @State private var loadedFromStatus = false

    var body: some View {
        TabView {
            generalTab
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }

            networkTab
                .tabItem {
                    Label("Network", systemImage: "network")
                }
        }
        .frame(width: 460, height: 360)
        .onAppear {
            model.refreshLoginItem()
            syncFieldsFromStatus(force: true)
            Task {
                await model.refresh()
                syncFieldsFromStatus(force: false)
            }
        }
        .onChange(of: model.status) { _, _ in
            if !loadedFromStatus {
                syncFieldsFromStatus(force: true)
            }
        }
    }

    private var generalTab: some View {
        Form {
            Section("Startup") {
                Toggle(
                    String(localized: "Launch at login"),
                    isOn: Binding(
                        get: { model.launchAtLogin },
                        set: { model.setLaunchAtLogin($0) }
                    )
                )

                if model.loginItemRequiresApproval {
                    Text("Allow AirClipboard in System Settings › General › Login Items.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if let err = model.loginItemError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }

            if updater.isEnabled {
                Section("Updates") {
                    Toggle(String(localized: "Check for updates automatically"), isOn: $updater.automaticallyChecks)
                    Button("Check for Updates…") { updater.checkForUpdates() }
                        .disabled(!updater.canCheck)
                }
            }

            if let st = model.status {
                Section("Device") {
                    TextField("Device Name", text: $deviceName)
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Spacer()
                        Button("Save Device Name") {
                            Task {
                                _ = await model.updateConfig(
                                    deviceName: deviceName,
                                    listenAddr: nil,
                                    relayUrl: nil,
                                    relayToken: nil
                                )
                            }
                        }
                        .disabled(model.isBusy || !st.paired || deviceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                Section("About") {
                    LabeledContent("Daemon Version", value: st.daemonVersion)
                    if let lanIp = st.lanIp, !lanIp.isEmpty {
                        LabeledContent("LAN IP", value: lanIp)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var networkTab: some View {
        Form {
            if let st = model.status, st.paired {
                Section("LAN Direct Listener") {
                    TextField("Port or Address", text: $directPort, prompt: Text("47890"))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))

                    if let err = st.directError, !err.isEmpty {
                        Label(err, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if st.isDirectReady {
                        Label(
                            String(localized: "Listening on \(st.directAddr ?? st.listenAddr ?? ":47890")"),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(.green)
                    }

                    if let lanIp = st.lanIp, !lanIp.isEmpty {
                        LabeledContent("LAN Address", value: "http://\(lanIp):\(normalizedPortDisplay(directPort))")
                            .font(.caption.monospaced())
                    }
                }

                Section("Blind Relay") {
                    TextField("Relay URL", text: $relayURL, prompt: Text("http://192.168.1.10:47891"))
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))

                    SecureField("Relay Token (optional)", text: $relayToken, prompt: Text(st.relayTokenSet == true ? "Configured (leave blank to keep)" : "None"))
                        .textFieldStyle(.roundedBorder)

                    HStack {
                        Circle()
                            .fill(st.connected ? Color.green : Color.secondary.opacity(0.5))
                            .frame(width: 8, height: 8)
                        Text(st.connected ? "Relay connected" : "Relay disconnected (LAN Direct still works)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if let err = model.configError {
                    Text(err)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                if let saved = model.configSavedNotice {
                    Text(saved)
                        .font(.caption)
                        .foregroundStyle(.green)
                }

                HStack {
                    Spacer()
                    Button("Save & Apply") {
                        Task { await saveNetworkSettings() }
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isBusy)
                }
            } else {
                Text("Create or join a channel from the menu bar first to configure network settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func syncFieldsFromStatus(force: Bool) {
        guard let st = model.status else { return }
        if !force && loadedFromStatus { return }
        deviceName = st.deviceName
        directPort = extractPortDisplay(from: st.listenAddr ?? st.directAddr ?? ":47890")
        relayURL = st.relayUrl ?? ""
        relayToken = ""
        loadedFromStatus = true
    }

    private func saveNetworkSettings() async {
        let listenAddr = normalizeListenAddr(directPort)
        let tokenToSend: String? = relayToken.isEmpty ? nil : relayToken
        let ok = await model.updateConfig(
            deviceName: nil,
            listenAddr: listenAddr,
            relayUrl: relayURL.trimmingCharacters(in: .whitespacesAndNewlines),
            relayToken: tokenToSend
        )
        if ok {
            syncFieldsFromStatus(force: true)
        }
    }

    private func extractPortDisplay(from addr: String) -> String {
        let trimmed = addr.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix(":") {
            return String(trimmed.dropFirst())
        }
        if let idx = trimmed.lastIndex(of: ":"), trimmed.hasPrefix("0.0.0.0:") || trimmed.hasPrefix("[::]:") {
            return String(trimmed[trimmed.index(after: idx)...])
        }
        return trimmed.isEmpty ? "47890" : trimmed
    }

    private func normalizeListenAddr(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return ":47890" }
        if Int(trimmed) != nil { return ":\(trimmed)" }
        return trimmed
    }

    private func normalizedPortDisplay(_ input: String) -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if let idx = trimmed.lastIndex(of: ":") {
            return String(trimmed[trimmed.index(after: idx)...])
        }
        return trimmed.isEmpty ? "47890" : trimmed
    }
}
