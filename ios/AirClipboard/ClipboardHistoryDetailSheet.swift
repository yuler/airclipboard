import AirClipboardKit
import SwiftUI

struct ClipboardHistoryDetailSheet: View {
    let item: ClipboardHistoryItem
    let targetName: String
    let routeSummary: String?
    let isBusy: Bool
    let onCopy: () -> Void
    let onSend: () -> Void
    let onToggleStar: () -> Void
    let onToggleArchive: () -> Void
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss

    private var byteSummary: String {
        ByteCountFormatter.string(fromByteCount: Int64(item.text.utf8.count), countStyle: .binary)
    }

    private var isCodeLike: Bool {
        item.text.contains("\n") || item.text.hasPrefix("http") || item.text.contains("ssh ") || item.text.contains("git ")
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        metadataCard
                        contentCard
                    }
                    .padding(16)
                }
                .background(Color(.systemGroupedBackground))

                Divider()

                actionDock
            }
            .navigationTitle("Clipboard Item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var metadataCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(item.deviceName ?? item.source.localizedLabel, systemImage: item.source.symbolName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                Spacer()

                if let routeSummary {
                    Text(routeSummary)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.green.opacity(0.14), in: Capsule())
                }
            }

            HStack(spacing: 4) {
                Text(item.source.directionVerb)
                Text(item.timestamp, format: .relative(presentation: .numeric))
                Text("·")
                Text("Text")
                Text("·")
                Text(byteSummary)
                if item.isStarred {
                    Image(systemName: "star.fill")
                        .foregroundStyle(.orange)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private var contentCard: some View {
        Text(item.text)
            .font(isCodeLike ? .system(.footnote, design: .monospaced) : .body)
            .foregroundStyle(.primary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private var actionDock: some View {
        HStack(spacing: 6) {
            dockButton(
                title: "Copy",
                systemImage: "doc.on.doc",
                tint: .accentColor,
                prominent: true
            ) {
                onCopy()
            }

            dockButton(
                title: "Send",
                systemImage: "paperplane",
                tint: .primary,
                disabled: isBusy
            ) {
                onSend()
            }

            dockButton(
                title: item.isStarred ? "Starred" : "Star",
                systemImage: item.isStarred ? "star.fill" : "star",
                tint: item.isStarred ? .orange : .primary
            ) {
                onToggleStar()
            }

            dockButton(
                title: item.isArchived ? "Unarchive" : "Archive",
                systemImage: item.isArchived ? "tray.and.arrow.up" : "archivebox",
                tint: item.isArchived ? .indigo : .primary
            ) {
                onToggleArchive()
            }

            dockButton(
                title: "Delete",
                systemImage: "trash",
                tint: .red
            ) {
                onDelete()
                dismiss()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemGroupedBackground))
    }

    private func dockButton(
        title: LocalizedStringKey,
        systemImage: String,
        tint: Color,
        prominent: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.subheadline.weight(.semibold))
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(prominent ? Color.white : tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(
                prominent ? Color.accentColor : Color(.tertiarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }
}
