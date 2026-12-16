import AirClipboardKit
import SwiftUI
import UIKit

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
        let count: Int = switch item.kind {
        case .text: item.text.utf8.count
        case .image, .file: item.byteSize ?? 0
        }
        return ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .binary)
    }

    private var kindLabel: String {
        switch item.kind {
        case .text: String(localized: "Text")
        case .image:
            if let w = item.width, let h = item.height, w > 0, h > 0 {
                "\(w)×\(h)"
            } else {
                String(localized: "Image")
            }
        case .file: String(localized: "File")
        }
    }

    private var mediaURL: URL? {
        AirClipboardService.history.mediaURL(for: item)
    }

    private var mediaImage: UIImage? {
        guard item.kind == .image,
              let data = AirClipboardService.history.mediaData(for: item)
        else { return nil }
        return UIImage(data: data)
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
                if let url = mediaURL {
                    ToolbarItem(placement: .topBarLeading) {
                        ShareLink(item: url) {
                            Image(systemName: "square.and.arrow.up")
                        }
                        .accessibilityLabel("Share")
                    }
                }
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
                Text(kindLabel)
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

    @ViewBuilder
    private var contentCard: some View {
        switch item.kind {
        case .text:
            Text(item.text)
                .font(isCodeLike ? .system(.footnote, design: .monospaced) : .body)
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
                .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
        case .image:
            VStack(spacing: 10) {
                if let uiImage = mediaImage {
                    Image(uiImage: uiImage)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 360)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    ContentUnavailableView("Image Unavailable", systemImage: "photo")
                        .frame(height: 160)
                }
                if let name = item.filename, !name.isEmpty {
                    Text(name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
        case .file:
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(Color.indigo.opacity(0.14))
                        .frame(width: 52, height: 52)
                    Image(systemName: "doc.fill")
                        .font(.title2)
                        .foregroundStyle(.indigo)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(item.filename ?? String(localized: "File"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text("\(item.mime ?? "application/octet-stream") · \(byteSummary)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
        }
    }

    private var actionDock: some View {
        HStack(spacing: 6) {
            if item.kind == .file, let url = mediaURL {
                ShareLink(item: url) {
                    VStack(spacing: 4) {
                        Image(systemName: "square.and.arrow.up")
                            .font(.subheadline.weight(.semibold))
                        Text("Save")
                            .font(.caption2.weight(.medium))
                            .lineLimit(1)
                    }
                    .foregroundStyle(Color.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            } else {
                dockButton(
                    title: item.kind == .image ? "Copy Image" : "Copy",
                    systemImage: "doc.on.doc",
                    tint: .accentColor,
                    prominent: true
                ) {
                    onCopy()
                }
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
