import AirClipboardKit
import AppIntents
import SwiftUI

struct HomeView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            List {
                Section {
                    // PasteButton reads the clipboard without the paste prompt.
                    LabeledContent {
                        PasteButton(payloadType: String.self) { strings in
                            let text = strings.first ?? ""
                            Task { @MainActor in await model.push(text) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonBorderShape(.capsule)
                        .disabled(model.busy)
                    } label: {
                        Label("Push Clipboard", systemImage: "arrow.up.doc")
                    }
                    Button("Pull from Computer", systemImage: "arrow.down.doc") {
                        Task { await model.pull() }
                    }
                    .disabled(model.busy)
                } footer: {
                    if let result = model.lastResult { Text(result) }
                }

                Section {
                    ForEach(rows, id: \.title) { row in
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
            .refreshable { await model.probe() }
            .toolbar {
                NavigationLink {
                    SettingsView(pairing: pairing)
                } label: {
                    Image(systemName: "gearshape")
                }
                .accessibilityLabel("Settings")
            }
        }
    }

    private struct Row {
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
        return results.map { r in
            switch r.target {
            case .direct(let url, .lan):
                Row(title: String(localized: "LAN"), detail: url.host() ?? "", symbol: "wifi", millis: r.millis)
            case .direct(let url, .tailscale):
                Row(title: String(localized: "Tailscale"), detail: url.host() ?? "", symbol: "point.3.connected.trianglepath.dotted", millis: r.millis)
            case .relay(let url):
                Row(title: String(localized: "Relay"), detail: url.host() ?? "", symbol: "cloud", millis: r.millis)
            }
        }
    }
}

struct SettingsView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model
    @State private var name = ""
    @State private var confirmLeave = false

    var body: some View {
        Form {
            Section {
                TextField("Device Name", text: $name)
                    .textInputAutocapitalization(.words)
                    .onSubmit { model.rename(name) }
            } header: {
                Text("This iPhone")
            }

            Section("Channel") {
                LabeledContent("Relay", value: pairing.relayURL.absoluteString)
                LabeledContent("Channel", value: channelPrefix)
                LabeledContent("Direct Endpoints", value: "\(AirClipboardService.cache.candidates(for: pairing).count)")
            }

            Section {
                Button("Leave Channel", role: .destructive) { confirmLeave = true }
            } footer: {
                Text("Deletes the Master Secret from this iPhone. Other devices stay paired. If this iPhone is lost, Re-key from a computer instead.")
            }
        }
        .navigationTitle("Settings")
        .onAppear { name = pairing.deviceName }
        .onDisappear { model.rename(name) }
        .confirmationDialog("Leave this Channel?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave Channel", role: .destructive) { model.leave() }
        } message: {
            Text("You will need the pairing QR code again to rejoin.")
        }
    }

    private var channelPrefix: String {
        ((try? pairing.keys().channelID).map { String($0.prefix(8)) } ?? "") + "…"
    }
}
