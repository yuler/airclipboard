import AppKit
import ApplicationServices
import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var updater: AppUpdater
    @ObservedObject var history: ClipboardHistoryStore
    @ObservedObject var hotKey: HotKeyManager

    @State private var deviceName = ""
    @State private var directPort = "47890"
    @State private var relayEnabled = false
    @State private var relayURL = ""
    @State private var relayToken = ""
    @State private var loadedFromStatus = false
    @State private var hasAccessibility = AXIsProcessTrusted()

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
        .frame(width: 480, height: 470)
        .onAppear {
            model.refreshLoginItem()
            hasAccessibility = AXIsProcessTrusted()
            syncFieldsFromStatus(force: true)
            Task {
                await model.refresh()
                syncFieldsFromStatus(force: false)
            }
        }
        .onChange(of: model.status) { oldValue, newValue in
            if !loadedFromStatus || oldValue?.activeGroupId != newValue?.activeGroupId {
                syncFieldsFromStatus(force: true, resetRelayInput: true)
            }
        }
    }

    private var generalTab: some View {
        Form {
            Section("Daemon") {
                DaemonStatusBar(model: model)
            }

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

            Section("Shortcuts & Sync Behavior") {
                Toggle(
                    String(localized: "Broadcast shortcut"),
                    isOn: Binding(
                        get: { hotKey.isBroadcastEnabled },
                        set: { hotKey.setBroadcastEnabled($0) }
                    )
                )

                HStack {
                    Text("Broadcast Clipboard")
                    Spacer()
                    HotKeyRecorderButton(
                        shortcut: hotKey.broadcastShortcut,
                        isEnabled: hotKey.isBroadcastEnabled,
                        onRecord: { hotKey.updateBroadcastShortcut($0) },
                        onRecordingChanged: { hotKey.setSuspended($0) }
                    )
                    Button("Reset") {
                        hotKey.resetBroadcastToDefault()
                    }
                    .controlSize(.small)
                    .disabled(!hotKey.isBroadcastEnabled || hotKey.broadcastShortcut == .defaultBroadcastShortcut)
                }

                if hotKey.isBroadcastEnabled, let error = hotKey.broadcastRegistrationError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                Toggle(
                    String(localized: "History panel shortcut"),
                    isOn: Binding(
                        get: { hotKey.isEnabled },
                        set: { hotKey.setEnabled($0) }
                    )
                )

                HStack {
                    Text("Floating History Panel")
                    Spacer()
                    HotKeyRecorderButton(
                        shortcut: hotKey.shortcut,
                        isEnabled: hotKey.isEnabled,
                        onRecord: { hotKey.updateShortcut($0) },
                        onRecordingChanged: { hotKey.setSuspended($0) }
                    )
                    Button("Reset") {
                        hotKey.resetToDefault()
                    }
                    .controlSize(.small)
                    .disabled(!hotKey.isEnabled || hotKey.shortcut == .defaultShortcut)
                }

                if hotKey.isEnabled, let error = hotKey.shortcutRegistrationError {
                    Label(error, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }

                if let st = model.status, st.paired {
                    Toggle(
                        String(localized: "Auto-write incoming broadcasts to clipboard"),
                        isOn: Binding(
                            get: { st.isAutoWriteClipboardEnabled },
                            set: { model.setAutoWriteClipboard($0) }
                        )
                    )
                    Toggle(
                        String(localized: "Auto-broadcast every ⌘C copy"),
                        isOn: Binding(
                            get: { st.isAutoBroadcastEnabled },
                            set: { model.setAutoBroadcast($0) }
                        )
                    )
                }

                Toggle(String(localized: "Auto-paste on selection"), isOn: $history.autoPasteEnabled)

                if history.autoPasteEnabled && !hasAccessibility {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.raised.fill")
                            .foregroundStyle(.orange)
                        Text("Accessibility permission is needed for auto-paste (copy-only works without it).")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open System Settings") {
                            openAccessibilitySettings()
                        }
                        .controlSize(.small)
                    }
                }

                HStack {
                    Text("Shared group items: \(model.recent.count)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Clear Group History", role: .destructive) {
                        model.clearHistory()
                    }
                    .controlSize(.small)
                    .disabled(model.recent.isEmpty)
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
            Section("Daemon") {
                DaemonStatusBar(model: model)
            }

            if model.attachment == .attached {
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
                        Toggle(
                            String(localized: "Enable cross-network relay"),
                            isOn: Binding(
                                get: { relayEnabled },
                                set: { setRelayEnabled($0) }
                            )
                        )
                        .disabled(model.isBusy)

                        if relayEnabled {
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
                        } else {
                            Text("LAN-only mode (Blind Relay disabled)")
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
                    Section("Channel") {
                        Text("This device is not paired to a channel yet. Create a channel to configure LAN Direct and Relay settings.")
                            .font(.callout)
                            .foregroundStyle(.secondary)

                        Button("Create Channel") {
                            Task {
                                await model.initNewChannel()
                                syncFieldsFromStatus(force: true)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(model.isBusy)

                        if let err = model.pairingError {
                            Text(err)
                                .font(.caption)
                                .foregroundStyle(.red)
                        }
                    }
                }
            } else {
                Text("Start the daemon above to configure network settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }

    private func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func syncFieldsFromStatus(force: Bool, resetRelayInput: Bool = false) {
        guard let st = model.status else { return }
        if !force && loadedFromStatus { return }
        deviceName = st.deviceName
        directPort = extractPortDisplay(from: st.listenAddr ?? st.directAddr ?? ":47890")
        let statusRelayURL = (st.relayUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        relayEnabled = Self.isRelayEnabled(for: statusRelayURL)
        if resetRelayInput || !loadedFromStatus || !statusRelayURL.isEmpty {
            relayURL = statusRelayURL
        }
        relayToken = ""
        loadedFromStatus = true
    }

    private func setRelayEnabled(_ enabled: Bool) {
        guard enabled != relayEnabled else { return }
        relayEnabled = enabled
        if !enabled, Self.shouldClearRelayOnDisable(currentStatusRelayURL: model.status?.relayUrl) {
            Task {
                let ok = await model.updateConfig(
                    deviceName: nil,
                    listenAddr: nil,
                    relayUrl: "",
                    relayToken: nil
                )
                if !ok {
                    relayEnabled = Self.isRelayEnabled(for: model.status?.relayUrl)
                }
            }
        }
    }

    private func saveNetworkSettings() async {
        let listenAddr = normalizeListenAddr(directPort)
        let resolvedRelayURL = Self.resolvedRelayURLForSave(relayEnabled: relayEnabled, input: relayURL)
        let tokenToSend: String? = (relayEnabled && !relayToken.isEmpty) ? relayToken : nil
        let ok = await model.updateConfig(
            deviceName: nil,
            listenAddr: listenAddr,
            relayUrl: resolvedRelayURL,
            relayToken: tokenToSend
        )
        if ok {
            syncFieldsFromStatus(force: true)
        }
    }

    static func isRelayEnabled(for relayUrl: String?) -> Bool {
        !(relayUrl ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func shouldClearRelayOnDisable(currentStatusRelayURL: String?) -> Bool {
        isRelayEnabled(for: currentStatusRelayURL)
    }

    static func resolvedRelayURLForSave(relayEnabled: Bool, input: String) -> String {
        relayEnabled ? input.trimmingCharacters(in: .whitespacesAndNewlines) : ""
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
