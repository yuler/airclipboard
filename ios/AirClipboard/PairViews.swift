import AirClipboardKit
import SwiftUI
import VisionKit

extension PairingURI: @retroactive Identifiable {
    public var id: String { relayURL.absoluteString + Base64URL.encode(masterSecret) }
}

struct UnpairedView: View {
    @Environment(AppModel.self) private var model
    @State private var scanning = false

    var body: some View {
        NavigationStack {
            VStack(spacing: 20) {
                Spacer()

                Image(systemName: "qrcode")
                    .font(.system(size: 30, weight: .medium))
                    .foregroundStyle(.white)
                    .frame(width: 68, height: 68)
                    .background(
                        LinearGradient(colors: [.blue, .indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                        in: RoundedRectangle(cornerRadius: 22)
                    )
                    .shadow(color: .blue.opacity(0.25), radius: 12, y: 7)

                VStack(spacing: 8) {
                    Text("Pair Your First Device")
                        .font(.title3.weight(.bold))
                    Text("Scan the QR code from AirClipboard on your Mac, Linux, or Windows PC to sync clipboards end-to-end encrypted.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }

                VStack(spacing: 10) {
                    Button {
                        scanning = true
                    } label: {
                        Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                            .font(.subheadline.weight(.semibold))
                            .frame(maxWidth: 240)
                    }
                    .airGlassProminentButton()
                    .controlSize(.large)

                    PasteButton(payloadType: String.self) { strings in
                        guard let raw = strings.first else { return }
                        Task { @MainActor in model.submitPairing(raw) }
                    }
                    .buttonBorderShape(.capsule)
                    .controlSize(.large)
                    .airGlassButton()
                }
                .padding(.top, 4)

                Text("Direct LAN · Tailscale · Blind E2EE Relay")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 8)

                Spacer()
            }
            .padding(.horizontal, 24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.systemGroupedBackground))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        Form { AppearanceSettings() }.modifier(SettingsTitle())
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("Settings")
                }
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        scanning = true
                    } label: {
                        Label("Scan QR", systemImage: "qrcode.viewfinder")
                            .labelStyle(.titleAndIcon)
                            .font(.subheadline.weight(.semibold))
                    }
                    .airGlassProminentButton()
                    .controlSize(.small)
                }
            }
        }
        .sheet(isPresented: $scanning) {
            ScannerSheet { raw in
                scanning = false
                model.submitPairing(raw)
            }
        }
    }
}

struct ScannerSheet: View {
    let onScan: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                    QRScannerView(onScan: onScan).ignoresSafeArea()
                } else {
                    ContentUnavailableView(
                        "Camera Unavailable",
                        systemImage: "camera",
                        description: Text("Allow camera access in Settings, or paste the Pairing URI instead.")
                    )
                }
            }
            .navigationTitle("Scan Pairing Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
    }
}

struct QRScannerView: UIViewControllerRepresentable {
    let onScan: (String) -> Void

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            isHighlightingEnabled: true
        )
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }

    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onScan: onScan) }

    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let onScan: (String) -> Void
        private var done = false

        init(onScan: @escaping (String) -> Void) { self.onScan = onScan }

        func dataScanner(_ scanner: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            for case .barcode(let code) in items {
                guard !done, let value = code.payloadStringValue else { continue }
                done = true
                scanner.stopScanning()
                onScan(value)
                return
            }
        }
    }
}

/// Every pairing path lands here so the user sees the Relay/Direct endpoints before saving.
struct PairConfirmView: View {
    let uri: PairingURI
    let isUpdatingExisting: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var hostName = ""
    @State private var name = DeviceModel.name

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Computer Name", text: $hostName)
                        .textInputAutocapitalization(.words)
                    LabeledContent("Relay", value: uri.relayURL.absoluteString)
                    LabeledContent("Direct Endpoints", value: "\(uri.directEndpoints.count)")
                    ForEach(Array(uri.directEndpoints.enumerated()), id: \.offset) { idx, endpoint in
                        LabeledContent(
                            uri.directEndpoints.count == 1 ? "Direct" : "Direct \(idx + 1)",
                            value: endpoint.absoluteString
                        )
                    }
                    if uri.relayToken != nil {
                        LabeledContent("Relay Token", value: AppLanguage.text("Included"))
                    }
                } header: {
                    Text("Target Computer")
                } footer: {
                    Text("Only pair with a device you recognize. The Master Secret stays in this iPhone's Keychain and is never synced to iCloud.")
                }

                Section {
                    TextField("Device Name", text: $name)
                        .textInputAutocapitalization(.words)
                } header: {
                    Text("This iPhone")
                } footer: {
                    Text("Other devices show this name next to what you push.")
                }

                if isUpdatingExisting {
                    Section {
                        Label("This updates the existing paired device with the latest network addresses.", systemImage: "arrow.triangle.2.circlepath")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle(isUpdatingExisting ? "Update Paired Device" : "Add Device")
            .navigationBarTitleDisplayMode(.inline)
            .onAppear {
                hostName = uri.hostName
                    ?? uri.directEndpoints.first?.host()
                    ?? uri.relayURL.host()
                    ?? "Computer"
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(isUpdatingExisting ? "Update" : "Pair") {
                        model.confirmPairing(deviceName: name, hostName: hostName)
                    }
                }
            }
        }
        .interactiveDismissDisabled()
    }
}
