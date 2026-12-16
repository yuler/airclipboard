import AirClipboardKit
import SwiftUI
import UIKit

struct SettingsView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var name = ""
    @State private var scanning = false
    @State private var showingAllowPaste = false
    @State private var showingShortcutsGuide = false
    @State private var renamingTarget: Pairing?
    @State private var renameDraft = ""
    @State private var deletingTarget: Pairing?
    @State private var confirmingClearHistory = false

    var body: some View {
        Form {
            liveReceiveSection
            pastePermissionSection
            routesSection
            shortcutsSection
            pairedDevicesSection

            Section {
                TextField("Device Name", text: $name)
                    .textInputAutocapitalization(.words)
                    .onSubmit { model.rename(name) }
            } header: {
                Text("This iPhone")
            }

            Section {
                Toggle(
                    "Auto-read on open",
                    isOn: Binding(
                        get: { model.autoCaptureClipboard },
                        set: { model.setAutoCaptureClipboard($0) }
                    )
                )

                Button("Clear History for All Devices", role: .destructive) {
                    confirmingClearHistory = true
                }
                .disabled(model.history.isEmpty)
            } header: {
                Text("Clipboard History")
            } footer: {
                Text("Turn off Auto-read if \"Paste from Other Apps\" is not set to Allow.")
            }

            Section("Active Channel") {
                LabeledContent("Target", value: pairing.displayName)
                LabeledContent("Relay", value: pairing.relayURL.absoluteString)
                LabeledContent("Channel", value: channelPrefix)
                LabeledContent("Direct Endpoints", value: "\(AirClipboardService.cache.candidates(for: pairing).count)")
            }
        }
        .navigationTitle("Settings")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { name = pairing.deviceName }
        .onChange(of: pairing.id) { _, _ in name = pairing.deviceName }
        .onDisappear { model.rename(name) }
        .sheet(isPresented: $scanning) {
            ScannerSheet { raw in
                scanning = false
                model.submitPairing(raw)
            }
        }
        .sheet(isPresented: $showingAllowPaste) {
            AllowPasteSetupSheet()
        }
        .sheet(isPresented: $showingShortcutsGuide) {
            ShortcutsGuideSheet()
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

    // MARK: Sections

    private var liveReceiveSection: some View {
        Section {
            Toggle(
                isOn: Binding(
                    get: { model.liveSyncEnabled },
                    set: { model.setLiveSyncEnabled($0) }
                )
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Real-time Sync")
                    Text("Foreground live receive on LAN & Relay")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Toggle(
                isOn: Binding(
                    get: { model.autoCopyIncoming },
                    set: { model.setAutoCopyIncoming($0) }
                )
            ) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Auto-copy Incoming")
                    Text("Write PC pushes to iPhone clipboard")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Live Receive")
        }
    }

    private var pastePermissionSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Permission Status")
                    Text("Avoids iOS prompt on auto-read & Shortcuts")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if model.pastePermissionVerified {
                    Label("Configured", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.green.opacity(0.14), in: Capsule())
                } else {
                    Text("Not Verified")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.orange)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.orange.opacity(0.14), in: Capsule())
                }
            }

            Button {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            } label: {
                LabeledContent("Open iOS Settings") {
                    Image(systemName: "arrow.up.right.square")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Button {
                showingAllowPaste = true
            } label: {
                LabeledContent("Test Paste & Mark Configured") {
                    Text("Verify")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text("Paste from Other Apps")
        }
    }

    private var routesSection: some View {
        Section {
            ForEach(routeRows) { row in
                LabeledContent {
                    if let ms = row.millis {
                        Text("\(ms) ms")
                            .font(.subheadline.monospacedDigit().weight(.medium))
                            .foregroundStyle(.green)
                    } else if row.isWSConnected {
                        Text("Live")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.green)
                    } else if model.probing {
                        ProgressView()
                    } else {
                        Text("Unreachable")
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Label {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(row.title)
                            Text(row.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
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
            Text("Push, Pull, and Live Sync try LAN or Tailscale first and fall back to the E2EE Relay.")
        }
    }

    private var shortcutsSection: some View {
        Section {
            Button {
                showingShortcutsGuide = true
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "bolt.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Setup Guide & Triggers")
                            .foregroundStyle(.primary)
                        Text("Control Center, Action Button, Back Tap")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        } header: {
            Text("Shortcuts & Triggers")
        }
    }

    private var pairedDevicesSection: some View {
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
    }

    // MARK: Helpers

    private func pairedDeviceRow(_ item: Pairing) -> some View {
        let isActive = (item.id == pairing.id)
        return HStack(spacing: 10) {
            Button {
                model.switchTo(id: item.id)
            } label: {
                HStack(spacing: 10) {
                    Circle()
                        .fill(isActive ? ((model.hasReachableRoute || model.isLiveWSConnected) ? Color.green : Color.orange) : Color.secondary.opacity(0.35))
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
        let status = String(localized: "WS Connected")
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
                    title: String(localized: "LAN"),
                    detail: routeDetail(host: url.host() ?? "", isWSConnected: wsConnected),
                    symbol: "wifi",
                    millis: r.millis,
                    isWSConnected: wsConnected
                )
            case .direct(let url, .tailscale):
                return RouteRow(
                    id: "ts-\(idx)-\(url.absoluteString)",
                    title: String(localized: "Tailscale"),
                    detail: routeDetail(host: url.host() ?? "", isWSConnected: wsConnected),
                    symbol: "point.3.connected.trianglepath.dotted",
                    millis: r.millis,
                    isWSConnected: wsConnected
                )
            case .relay(let url):
                return RouteRow(
                    id: "relay-\(idx)-\(url.absoluteString)",
                    title: String(localized: "Relay"),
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
