import SwiftUI

struct PairView: View {
    @ObservedObject var model: AppModel
    @State private var copied = false
    @State private var confirmingReset = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Pair New Device").font(.subheadline.bold())
                Spacer()
                Button("← Back") { model.screen = .main }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if let uri = model.pairingURI {
                HStack {
                    Spacer()
                    QRCodeView(text: uri, size: 164)
                    Spacer()
                }

                Text(uri)
                    .font(.system(.caption2, design: .monospaced))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(6)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))

                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .font(.caption)
                        .padding(.top, 1)
                    Text("Contains your Master Secret. Only scan with your own devices. Use Guest Share for others.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.orange.opacity(0.35), lineWidth: 1))

                if confirmingReset {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Reset Master Secret?")
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                        Text("All other devices will stop syncing until re-paired.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        HStack {
                            Button("Cancel") { confirmingReset = false }
                            Spacer()
                            Button("Reset Key", role: .destructive) {
                                confirmingReset = false
                                Task { await model.resetKey() }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                            .disabled(model.isBusy)
                        }
                        .controlSize(.small)
                    }
                    .padding(8)
                    .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.red.opacity(0.35), lineWidth: 1))
                } else {
                    HStack {
                        Button(copied ? "Copied" : "Copy Pairing URI") {
                            model.copyToClipboard(uri, concealed: true)
                            copied = true
                            Task {
                                try? await Task.sleep(nanoseconds: 1_500_000_000)
                                copied = false
                            }
                        }
                        .frame(maxWidth: .infinity)

                        Button("Reset Key", role: .destructive) {
                            confirmingReset = true
                        }
                        .frame(maxWidth: .infinity)
                        .disabled(model.isBusy)
                    }
                    .controlSize(.small)
                }
            } else if let err = model.pairingError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Retry") { Task { await model.loadPairingURI() } }
                    .controlSize(.small)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 160)
            }
        }
        .task {
            await model.loadPairingURI()
        }
    }
}
