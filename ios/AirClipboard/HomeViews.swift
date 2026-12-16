import AirClipboardKit
import AppIntents
import SwiftUI

struct HomeView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var scanning = false
    @State private var pendingBroadcast: PendingBroadcast?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // PasteButton reads the clipboard without the paste prompt, then shows a read-only confirmation sheet.
                    LabeledContent {
                        PasteButton(payloadType: String.self) { strings in
                            let text = strings.first ?? ""
                            Task { @MainActor in
                                if text.isEmpty {
                                    model.reportEmptyClipboard()
                                } else {
                                    pendingBroadcast = PendingBroadcast(text: text)
                                }
                            }
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.capsule)
                        .disabled(model.busy)
                    } label: {
                        Label("Broadcast Clipboard", systemImage: "arrow.up.right.circle")
                    }
                } footer: {
                    if let result = model.lastResult { Text(result) }
                }

                RecentHistorySection(targetName: pairing.displayName)

                Section {
                    ForEach(rows, id: \.id) { row in
                        LabeledContent {
                            if let ms = row.millis {
                                Text("\(ms) ms").foregroundStyle(.green)
                            } else if model.probing {
                                ProgressView()
                            } else {
                                Text("Unreachable").foregroundStyle(.secondary)
                            }
                        } label: {
                            Label {
                                Text(row.title)
                                Text(row.detail)
                            } icon: {
                                Image(systemName: row.symbol)
                            }
                        }
                    }
                } header: {
                    HStack {
                        Text("Routes")
                        Spacer()
                        Button("Test") { Task { await model.probe() } }
                            .font(.footnote)
                            .disabled(model.probing)
                    }
                } footer: {
                    Text("Push and Pull try computers on your network or Tailscale first and always fall back to the Relay.")
                }

                Section {
                    Button("Allow Paste from Other Apps", systemImage: "doc.on.clipboard") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                } header: {
                    Text("Shortcuts")
                } footer: {
                    Text("Add Push Clipboard and Pull Clipboard to Control Center, the Action Button, or Back Tap. Set Settings › AirClipboard › Paste from Other Apps to Allow so Push runs without a prompt.")
                }

                Section {
                    ShortcutsLink()
                        .shortcutsLinkStyle(.automaticOutline)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("AirClipboard")
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                async let syncTask: Void = model.syncHistory()
                async let probeTask: Void = model.probe()
                _ = await (syncTask, probeTask)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    deviceSwitcherMenu
                }
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        scanning = true
                    } label: {
                        Image(systemName: "qrcode.viewfinder")
                    }
                    .accessibilityLabel("Scan New Device")

                    NavigationLink {
                        SettingsView(pairing: pairing)
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
            }
            .sheet(isPresented: $scanning) {
                ScannerSheet { raw in
                    scanning = false
                    model.submitPairing(raw)
                }
            }
            .sheet(item: $pendingBroadcast) { draft in
                BroadcastConfirmSheet(
                    text: draft.text,
                    targetName: pairing.displayName,
                    isBusy: model.busy,
                    onConfirm: {
                        let text = draft.text
                        pendingBroadcast = nil
                        Task { @MainActor in await model.push(text) }
                    },
                    onCancel: {
                        pendingBroadcast = nil
                    }
                )
            }
        }
    }

    private var deviceSwitcherMenu: some View {
        Menu {
            ForEach(model.pairings) { item in
                Button {
                    model.switchTo(id: item.id)
                } label: {
                    if item.id == pairing.id {
                        Label(item.displayName, systemImage: "checkmark")
                    } else {
                        Text(item.displayName)
                    }
                }
            }

            Divider()

            Button {
                scanning = true
            } label: {
                Label("Scan New Device", systemImage: "qrcode.viewfinder")
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                Text(pairing.displayName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
        }
        .accessibilityLabel("Switch Paired Device")
    }

    private var statusDotColor: Color {
        if model.hasReachableRoute { return .green }
        if model.probing { return .orange }
        return .secondary
    }

    private struct Row: Identifiable {
        var id: String
        var title: String
        var detail: String
        var symbol: String
        var millis: Int?
    }

    private var rows: [Row] {
        let results = model.probes.isEmpty
            ? AirClipboardService.cache.candidates(for: pairing).map { ProbeResult(target: .direct($0, DirectKind($0)), millis: nil) }
                + [ProbeResult(target: .relay(pairing.relayURL), millis: nil)]
            : model.probes
        return results.enumerated().map { idx, r in
            switch r.target {
            case .direct(let url, .lan):
                Row(id: "lan-\(idx)-\(url.absoluteString)", title: String(localized: "LAN"), detail: url.host() ?? "", symbol: "wifi", millis: r.millis)
            case .direct(let url, .tailscale):
                Row(id: "ts-\(idx)-\(url.absoluteString)", title: String(localized: "Tailscale"), detail: url.host() ?? "", symbol: "point.3.connected.trianglepath.dotted", millis: r.millis)
            case .relay(let url):
                Row(id: "relay-\(idx)-\(url.absoluteString)", title: String(localized: "Relay"), detail: url.host() ?? "", symbol: "cloud", millis: r.millis)
            }
        }
    }
}

struct SettingsView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var scanning = false
    @State private var renamingTarget: Pairing?
    @State private var renameDraft = ""
    @State private var deletingTarget: Pairing?
    @State private var confirmingClearHistory = false

    var body: some View {
        Form {
            Section {
                ForEach(model.pairings) { item in
                    pairedDeviceRow(item)
                }

                Button {
                    scanning = true
                } label: {
                    Label("Add Device (Scan QR)", systemImage: "qrcode.viewfinder")
                }
            } header: {
                Text("Paired Devices")
            } footer: {
                Text("Tap a device to switch where Push, Pull, Shortcuts, and Share Extension send your clipboard.")
            }

            Section {
                TextField("Device Name", text: $name)
                    .textInputAutocapitalization(.words)
                    .onSubmit { model.rename(name) }
            } header: {
                Text("This iPhone")
            }

            Section {
                Toggle(
                    "Auto-read clipboard on open",
                    isOn: Binding(
                        get: { model.autoCaptureClipboard },
                        set: { model.setAutoCaptureClipboard($0) }
                    )
                )

                Button("Clear History", role: .destructive) {
                    confirmingClearHistory = true
                }
                .disabled(model.history.isEmpty)
            } header: {
                Text("Clipboard History")
            } footer: {
                Text("Turn this off to avoid iOS paste prompts if \"Paste from Other Apps\" is not set to Allow.")
            }

            Section("Active Channel") {
                LabeledContent("Target", value: pairing.displayName)
                LabeledContent("Relay", value: pairing.relayURL.absoluteString)
                LabeledContent("Channel", value: channelPrefix)
                LabeledContent("Direct Endpoints", value: "\(AirClipboardService.cache.candidates(for: pairing).count)")
            }
        }
        .navigationTitle("Settings")
        .onAppear { name = pairing.deviceName }
        .onChange(of: pairing.id) { _, _ in name = pairing.deviceName }
        .onDisappear { model.rename(name) }
        .sheet(isPresented: $scanning) {
            ScannerSheet { raw in
                scanning = false
                model.submitPairing(raw)
            }
        }
        .alert(
            "Rename Device",
            isPresented: Binding(
                get: { renamingTarget != nil },
                set: { if !$0 { renamingTarget = nil } }
            ),
            presenting: renamingTarget
        ) { target in
            TextField("Device Name", text: $renameDraft)
            Button("Cancel", role: .cancel) { renamingTarget = nil }
            Button("Save") {
                model.renamePairedDevice(id: target.id, to: renameDraft)
                renamingTarget = nil
            }
        }
        .confirmationDialog(
            "Remove Paired Device?",
            isPresented: Binding(
                get: { deletingTarget != nil },
                set: { if !$0 { deletingTarget = nil } }
            ),
            titleVisibility: .visible,
            presenting: deletingTarget
        ) { target in
            Button("Remove \(target.displayName)", role: .destructive) {
                model.removePairedDevice(id: target.id)
                deletingTarget = nil
            }
        } message: { _ in
            Text("Deletes this channel's Master Secret from this iPhone. You can re-pair anytime by scanning its QR code.")
        }
        .confirmationDialog(
            "Clear Clipboard History?",
            isPresented: $confirmingClearHistory,
            titleVisibility: .visible
        ) {
            Button("Clear All", role: .destructive) { model.clearHistory() }
        } message: {
            Text("Removes all saved clipboard history from this iPhone.")
        }
    }

    private func pairedDeviceRow(_ item: Pairing) -> some View {
        let isActive = (item.id == pairing.id)
        return HStack(spacing: 10) {
            Button {
                model.switchTo(id: item.id)
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(isActive ? (model.hasReachableRoute ? Color.green : Color.orange) : Color.secondary.opacity(0.35))
                        .frame(width: 8, height: 8)

                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(item.displayName)
                                .font(.body.weight(isActive ? .semibold : .regular))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            if isActive {
                                Text("Active")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.green)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.green.opacity(0.15), in: Capsule())
                            }
                        }
                        Text(item.primaryAddress)
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                renameDraft = item.name ?? item.displayName
                renamingTarget = item
            } label: {
                Image(systemName: "pencil")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Rename")

            Button(role: .destructive) {
                deletingTarget = item
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Remove")
        }
    }

    private var channelPrefix: String {
        ((try? pairing.keys().channelID).map { String($0.prefix(8)) } ?? "") + "…"
    }
}
