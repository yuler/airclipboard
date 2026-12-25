import AirClipboardKit
import SwiftUI
import UIKit

/// Multi-item confirmation sheet presented after picking multiple photos or files on iOS.
struct BatchBroadcastConfirmSheet: View {
    @Binding var draft: PendingBatchBroadcast?
    let targetName: String
    let isBusy: Bool
    let onConfirm: (PendingBatchBroadcast) -> Void
    let onCancel: () -> Void

    private let columns = [GridItem(.adaptive(minimum: 96), spacing: 10)]

    var body: some View {
        if let current = draft {
            VStack(spacing: 14) {
                HStack {
                    Button("Cancel", action: onCancel).airGlassButton().controlSize(.small)
                    Spacer()
                    Image(systemName: "lock.shield").foregroundStyle(.secondary)
                        .accessibilityLabel("E2EE Encrypted")
                }
                .overlay {
                    Text("Send \(current.items.count) items to \(targetName)")
                        .font(.headline)
                        .lineLimit(1)
                        .padding(.horizontal, 74)
                }

                ScrollView {
                    LazyVGrid(columns: columns, spacing: 10) {
                        ForEach(current.items) { item in
                            tile(for: item)
                        }
                    }
                    .padding(.vertical, 2)
                }

                if !current.skippedReasons.isEmpty {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Skipped \(current.skippedReasons.count) item(s)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.orange)
                        Text(current.skippedReasons.prefix(2).joined(separator: " · "))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
                }

                HStack {
                    let formatted = ByteCountFormatter.string(fromByteCount: Int64(current.totalBytes), countStyle: .binary)
                    Text("\(current.items.count) items · \(formatted)")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if current.lanOnlyCount > 0 {
                        Text("\(current.lanOnlyCount) LAN only")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color.blue.opacity(0.14), in: Capsule())
                    }
                }

                Button {
                    onConfirm(current)
                } label: {
                    Label("Broadcast \(current.items.count) Items", systemImage: "paperplane")
                        .frame(maxWidth: .infinity)
                }
                .airGlassProminentButton()
                .controlSize(.large)
                .disabled(isBusy || current.items.isEmpty)
            }
            .padding(20)
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
    }

    private func tile(for item: BatchDraftItem) -> some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 4) {
                if let img = item.previewImage {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 76)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                } else {
                    RoundedRectangle(cornerRadius: 12)
                        .fill(Color(.tertiarySystemFill))
                        .frame(height: 76)
                        .overlay {
                            Image(systemName: "doc.fill")
                                .font(.title2)
                                .foregroundStyle(.secondary)
                        }
                }
                Text(item.filename)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
                Text(ByteCountFormatter.string(fromByteCount: Int64(item.byteSize), countStyle: .binary))
                    .font(.caption2)
                    .foregroundStyle(item.isLANOnly ? .blue : .secondary)
            }

            Button {
                removeItem(item.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.body)
                    .foregroundStyle(.white, Color.black.opacity(0.6))
            }
            .padding(4)
        }
    }

    private func removeItem(_ id: UUID) {
        guard var current = draft else { return }
        if let idx = current.items.firstIndex(where: { $0.id == id }) {
            current.items[idx].cleanupTempFile()
            current.items.remove(at: idx)
        }
        draft = current.items.isEmpty ? nil : current
    }
}
