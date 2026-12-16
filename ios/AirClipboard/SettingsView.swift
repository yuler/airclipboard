import AirClipboardKit
import SwiftUI

struct SettingsView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var editingName = false
    @State private var showingPasteTest = false
    @State private var showingGuide = false

    var body: some View {
        Form {
            AppearanceSettings()
                .listRowInsets(EdgeInsets(top: 8, leading: 15, bottom: 8, trailing: 15))
            Section("Clipboard") {
                Toggle(isOn: Binding(get: { model.liveSyncEnabled }, set: { model.setLiveSyncEnabled($0) })) {
                    SettingsLabel("Real-time Sync", "arrow.left.arrow.right", .teal)
                }
                Toggle(isOn: Binding(get: { model.autoCopyIncoming }, set: { model.setAutoCopyIncoming($0) })) {
                    SettingsLabel("Auto-copy Incoming", "doc.on.doc")
                }
                Toggle(isOn: Binding(get: { model.autoCaptureClipboard }, set: { enabled in
                    if enabled && !model.pastePermissionVerified {
                        showingPasteTest = true
                    } else {
                        model.setAutoCaptureClipboard(enabled)
                    }
                })) {
                    SettingsLabel("Auto-read on open", "doc.on.clipboard", .indigo)
                }
                Button { showingPasteTest = true } label: {
                    LabeledContent {
                        disclosure(Text(model.pastePermissionVerified ? "Passed" : "Not Tested"))
                    } label: {
                        SettingsLabel("Paste Test", "checkmark.shield", .teal).foregroundStyle(Color(uiColor: .label))
                    }
                }
                .tint(Color(uiColor: .label))
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 15, bottom: 6, trailing: 15))
            Section("Devices") {
                Button {
                    name = pairing.deviceName
                    editingName = true
                } label: {
                    LabeledContent {
                        disclosure(Text(pairing.deviceName))
                    } label: {
                        SettingsLabel("This iPhone", "iphone").foregroundStyle(Color(uiColor: .label))
                    }
                }
                .tint(Color(uiColor: .label))
                NavigationLink {
                    PairedDevicesView()
                } label: {
                    LabeledContent {
                        Text(pairing.displayName).lineLimit(1)
                    } label: {
                        SettingsLabel("Paired Devices", "point.3.connected.trianglepath.dotted", .indigo)
                    }
                }
                NavigationLink {
                    RoutesView(pairing: pairing)
                } label: {
                    LabeledContent {
                        if let route = model.bestRouteSummary {
                            Text(route)
                        } else if model.probing {
                            ProgressView()
                        } else {
                            Text("Offline")
                        }
                    } label: {
                        SettingsLabel("Routes", "wifi", .teal)
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 15, bottom: 6, trailing: 15))
            Section("Shortcuts") {
                Button { showingGuide = true } label: {
                    LabeledContent {
                        disclosure(Text("Set Up"))
                    } label: {
                        SettingsLabel("System Shortcuts", "bolt.fill", .indigo).foregroundStyle(Color(uiColor: .label))
                    }
                }
            }
            .listRowInsets(EdgeInsets(top: 6, leading: 15, bottom: 6, trailing: 15))
        }
        .font(.callout)
        .environment(\.defaultMinListRowHeight, 52)
        .listSectionSpacing(8)
        .contentMargins(.top, 8, for: .scrollContent)
        .modifier(SettingsTitle())
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showingPasteTest) { ShortcutsGuideSheet(pasteOnly: true) }
        .sheet(isPresented: $showingGuide) { ShortcutsGuideSheet() }
        .alert("Rename Device", isPresented: $editingName) {
            TextField("Device Name", text: $name)
            Button("Cancel", role: .cancel) {}
            Button("Save") { model.rename(name) }
        }
    }

    private func disclosure(_ value: Text) -> some View {
        HStack(spacing: 5) {
            value.lineLimit(1)
            Image(systemName: "chevron.right").font(.caption.weight(.semibold))
        }
        .foregroundStyle(.secondary)
    }
}

private struct PairedDevicesView: View {
    @Environment(AppModel.self) private var model
    @State private var scanning = false
    @State private var renamingTarget: Pairing?
    @State private var renameDraft = ""
    @State private var deletingTarget: Pairing?
    @State private var confirmingClearHistory = false

    var body: some View {
        Form {
            Section("Devices") {
                ForEach(model.pairings) { item in
                    Button { model.switchTo(id: item.id) } label: {
                        HStack {
                            SettingsLabel("\(item.displayName)", "iphone", .teal).foregroundStyle(Color(uiColor: .label)).lineLimit(1)
                            Spacer()
                            if item.id == model.pairing?.id {
                                Label("Active", systemImage: "checkmark").font(.subheadline)
                            }
                        }
                    }
                    .swipeActions {
                        Button(role: .destructive) { deletingTarget = item } label: {
                            Label("Remove", systemImage: "trash")
                        }
                        Button {
                            renameDraft = item.name ?? item.displayName
                            renamingTarget = item
                        } label: {
                            Label("Rename", systemImage: "pencil")
                        }.tint(.indigo)
                    }
                }
                Button { scanning = true } label: {
                    SettingsLabel("Scan New Device", "qrcode.viewfinder")
                }
            }
            Section("Shared History") {
                Button(role: .destructive) { confirmingClearHistory = true } label: {
                    SettingsLabel("Clear History for All Devices", "trash", .red)
                }.disabled(model.history.isEmpty)
            }
        }
        .navigationTitle("Paired Devices")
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
            Button("Clear for All Devices", role: .destructive) { model.clearHistory() }
        } message: {
            Text("Removes all shared history from this iPhone, other devices in the group, and the Relay queue.")
        }
    }

}

private struct RoutesView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section("Routes") {
                ForEach(routeRows) { row in
                    LabeledContent {
                        if let ms = row.millis {
                            Text("\(ms) ms").foregroundStyle(.green)
                        } else if row.isWSConnected {
                            Text("Live").foregroundStyle(.green)
                        } else if model.probing {
                            ProgressView()
                        } else {
                            Text("Unreachable")
                        }
                    } label: {
                        SettingsLabel("\(row.title) · \(row.detail)", row.symbol)
                    }
                    .font(.subheadline)
                    .minimumScaleFactor(0.78)
                    .textSelection(.enabled)
                }
                Button { Task { await model.probe() } } label: {
                    SettingsLabel("Test All Routes", "arrow.clockwise")
                }.disabled(model.probing)
            }
            Section("Active Channel") {
                LabeledContent("Target", value: pairing.displayName)
                LabeledContent("Relay", value: pairing.relayURL.absoluteString)
                LabeledContent("Channel", value: channelPrefix)
                LabeledContent("Direct Endpoints", value: "\(AirClipboardService.cache.candidates(for: pairing).count)")
            }
        }
        .navigationTitle("Routes")
    }

    private struct RouteRow: Identifiable {
        var id: String
        var title: String
        var detail: String
        var symbol: String
        var millis: Int?
        var isWSConnected: Bool
    }

    private func isLiveWSConnected(for target: ProbeResult.Target) -> Bool {
        guard case .connected(let kind, let host) = model.liveRouteState else { return false }
        switch (target, kind) {
        case (.direct(let url, .lan), .lan):
            return (url.host() ?? "") == host
        case (.direct(let url, .tailscale), .tailscale):
            return (url.host() ?? "") == host
        case (.relay(let url), .relay):
            return (url.host() ?? "") == host
        default:
            return false
        }
    }

    private func routeDetail(host: String, isWSConnected: Bool) -> String {
        guard isWSConnected else { return host }
        let status = AppLanguage.text("WS Connected")
        return host.isEmpty ? status : "\(host) · \(status)"
    }

    private var routeRows: [RouteRow] {
        let results = model.probes.isEmpty
            ? AirClipboardService.cache.candidates(for: pairing).map { ProbeResult(target: .direct($0, DirectKind($0)), millis: nil) }
                + [ProbeResult(target: .relay(pairing.relayURL), millis: nil)]
            : model.probes
        return results.enumerated().map { idx, r in
            let wsConnected = isLiveWSConnected(for: r.target)
            switch r.target {
            case .direct(let url, .lan):
                return RouteRow(
                    id: "lan-\(idx)-\(url.absoluteString)",
                    title: AppLanguage.text("LAN"),
                    detail: routeDetail(host: url.host() ?? "", isWSConnected: wsConnected),
                    symbol: "wifi",
                    millis: r.millis,
                    isWSConnected: wsConnected
                )
            case .direct(let url, .tailscale):
                return RouteRow(
                    id: "ts-\(idx)-\(url.absoluteString)",
                    title: AppLanguage.text("Tailscale"),
                    detail: routeDetail(host: url.host() ?? "", isWSConnected: wsConnected),
                    symbol: "point.3.connected.trianglepath.dotted",
                    millis: r.millis,
                    isWSConnected: wsConnected
                )
            case .relay(let url):
                return RouteRow(
                    id: "relay-\(idx)-\(url.absoluteString)",
                    title: AppLanguage.text("Relay"),
                    detail: routeDetail(host: url.host() ?? "", isWSConnected: wsConnected),
                    symbol: "cloud",
                    millis: r.millis,
                    isWSConnected: wsConnected
                )
            }
        }
    }

    private var channelPrefix: String {
        ((try? pairing.keys().channelID).map { String($0.prefix(8)) } ?? "") + "…"
    }
}
