import SwiftUI

struct UnpairedView: View {
    @ObservedObject var model: AppModel
    @State private var uriInput = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("This device is not paired yet.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Button {
                Task { await model.initNewChannel() }
            } label: {
                Text("Create New Channel")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.isBusy)

            HStack {
                Divider()
                Text("or").font(.caption).foregroundStyle(.secondary)
                Divider()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Paste a Pairing URI from another device")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("airclipboard://pair?...", text: $uriInput)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.caption, design: .monospaced))
                    .onSubmit {
                        Task { await model.pair(uri: uriInput) }
                    }

                Button {
                    Task { await model.pair(uri: uriInput) }
                } label: {
                    Text("Pair with URI")
                        .frame(maxWidth: .infinity)
                }
                .disabled(model.isBusy || uriInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if let err = model.pairingError {
                Text(err)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
