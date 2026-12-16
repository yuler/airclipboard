import AirClipboardKit
import SwiftUI

struct PendingBroadcast: Identifiable, Equatable {
    let id = UUID()
    let text: String
}

/// Read-only confirmation sheet presented after PasteButton reads the clipboard,
/// so the user can inspect the exact content before broadcasting it to the group.
struct BroadcastConfirmSheet: View {
    let text: String
    let targetName: String
    var routeSummary: String? = nil
    let isBusy: Bool
    let onConfirm: () -> Void
    let onCancel: () -> Void

    private static let maxPlaintextBytes = ClipClient.maxTextBytes

    private var byteCount: Int {
        text.utf8.count
    }

    private var isOversized: Bool {
        byteCount > Self.maxPlaintextBytes
    }

    private var sizeSummary: String {
        let chars = text.count
        let formattedBytes = ByteCountFormatter.string(fromByteCount: Int64(byteCount), countStyle: .binary)
        return String(localized: "\(chars) chars · \(formattedBytes)")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Label(targetName, systemImage: "paperplane.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)

                        Spacer()

                        Text(sizeSummary)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(isOversized ? .red : .secondary)
                    }

                    HStack {
                        if let routeSummary {
                            Text("Route: \(routeSummary)")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Label("E2EE Encrypted", systemImage: "lock.shield.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.green)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(Color(.secondarySystemGroupedBackground))

                if isOversized {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text("Text exceeds the 64 KiB broadcast limit.")
                            .font(.caption)
                            .foregroundStyle(.red)
                        Spacer()
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Color.red.opacity(0.08))
                }

                Divider()

                ScrollView {
                    Text(text)
                        .font(.body)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .background(Color(.systemGroupedBackground))
            }
            .navigationTitle("Confirm Broadcast")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: onCancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        onConfirm()
                    } label: {
                        Text("Broadcast")
                            .fontWeight(.semibold)
                    }
                    .disabled(isBusy || isOversized)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}
