import AppKit
import SwiftUI

struct HistoryPreviewPane: View {
    @ObservedObject var store: ClipboardHistoryStore
    let item: HistoryItem?
    let activeGroupName: String
    let isPaired: Bool
    let isBroadcasting: Bool
    let onPaste: (HistoryItem) -> Void
    let onBroadcast: (HistoryItem) -> Void
    let onDelete: (HistoryItem) -> Void

    var body: some View {
        if let item {
            VStack(spacing: 0) {
                contentArea(for: item)
                Divider()
                metadataStrip(for: item)
                Divider()
                actionBar(for: item)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc.on.clipboard")
                    .font(.system(size: 28))
                    .foregroundStyle(.tertiary)
                Text("Select an item to preview")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    @ViewBuilder
    private func contentArea(for item: HistoryItem) -> some View {
        switch item.kind {
        case .text:
            ScrollView {
                Text(item.text)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .image:
            VStack(spacing: 8) {
                if let nsImage = store.image(for: item) {
                    Image(nsImage: nsImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                        )
                        .shadow(color: .black.opacity(0.08), radius: 6, y: 2)
                        .padding(14)
                } else {
                    VStack(spacing: 6) {
                        Image(systemName: "photo")
                            .font(.system(size: 32))
                            .foregroundStyle(.tertiary)
                        Text("Image preview unavailable")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .file:
            VStack(spacing: 10) {
                Image(systemName: "doc.fill")
                    .font(.system(size: 36))
                    .foregroundStyle(Color.accentColor)
                Text(item.filename ?? String(localized: "File"))
                    .font(.headline)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                if let size = item.formattedByteSize {
                    Text(size)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let path = item.imagePath, FileManager.default.fileExists(atPath: path) {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    } label: {
                        Label("Reveal in Finder", systemImage: "folder")
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func metadataStrip(for item: HistoryItem) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                statusBadge(for: item)
                Text(item.source)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(item.timestamp, format: .dateTime.month().day().hour().minute())
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            if !item.metadataSummary.isEmpty {
                Text(item.metadataSummary)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private func statusBadge(for item: HistoryItem) -> some View {
        HStack(spacing: 4) {
            Image(systemName: item.isSynced ? "checkmark.circle.fill" : "laptopcomputer")
                .font(.caption2)
            Text(item.isSynced
                ? String(localized: "Synced · \(activeGroupName)")
                : String(localized: "Local only"))
                .font(.caption2.weight(.medium))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(
            (item.isSynced ? Color.green : Color.secondary).opacity(0.14),
            in: Capsule()
        )
        .foregroundStyle(item.isSynced ? Color.green : Color.secondary)
    }

    private func actionBar(for item: HistoryItem) -> some View {
        HStack(spacing: 8) {
            Button {
                onPaste(item)
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc.on.clipboard")
                    Text(store.autoPasteEnabled ? String(localized: "Paste") : String(localized: "Copy"))
                    Text("⏎")
                        .font(.caption2.monospaced())
                        .opacity(0.75)
                }
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)

            if item.kind != .file {
                Button {
                    onBroadcast(item)
                } label: {
                    HStack(spacing: 4) {
                        if isBroadcasting {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "arrow.up.right.circle")
                        }
                        Text(item.isSynced
                            ? String(localized: "Re-broadcast")
                            : String(localized: "Broadcast"))
                        Text("⌘⏎")
                            .font(.caption2.monospaced())
                            .opacity(0.75)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!isPaired || isBroadcasting)
                .help(isPaired
                    ? String(localized: "Broadcast to \(activeGroupName) (⌘⏎)")
                    : String(localized: "Pair a device group first"))
            }

            Spacer()

            Button(role: .destructive) {
                onDelete(item)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help(item.isSynced
                ? String(localized: "Delete from Group (⌘⌫)")
                : String(localized: "Delete Local Item (⌘⌫)"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
