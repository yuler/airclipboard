import AirClipboardKit
import SwiftUI
import UIKit

struct ClipboardHistoryDetailSheet: View {
    let item: ClipboardHistoryItem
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
        case .text: AppLanguage.text("Text")
        case .image:
            if let w = item.width, let h = item.height, w > 0, h > 0 {
                "\(w)×\(h)"
            } else {
                AppLanguage.text("Image")
            }
        case .file: AppLanguage.text("File")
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

                actionDock
            }
            .background(Color(.systemGroupedBackground))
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
        .presentationDetents([.fraction(0.88), .large])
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
                .frame(maxWidth: .infinity, minHeight: 300, alignment: .topLeading)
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
                    Text(item.filename ?? AppLanguage.text("File"))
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
        HStack(spacing: 12) {
            Group {
                if item.kind == .file, let url = mediaURL {
                    ShareLink(item: url) { Label("Save", systemImage: "square.and.arrow.down") }
                } else {
                    Button(action: onCopy) { Label("Copy", systemImage: "doc.on.doc") }
                }
            }
            .airGlassProminentButton()
            .controlSize(.large)
            .font(.callout.bold())
            .lineLimit(1)

            HStack(spacing: 0) {
                action("Send", "paperplane", onSend).disabled(isBusy)
                action(item.isStarred ? "Unstar" : "Star", item.isStarred ? "star.fill" : "star", onToggleStar)
                    .foregroundStyle(item.isStarred ? Color.orange : .primary)
                action(item.isArchived ? "Unarchive" : "Archive",
                       item.isArchived ? "tray.and.arrow.up" : "archivebox", onToggleArchive)
            }
            .airGlassSurface(in: Capsule())
            HistoryDeleteButton(count: 1) {
                onDelete()
                dismiss()
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private func action(_ title: LocalizedStringKey, _ icon: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Label(title, systemImage: icon)
                .labelStyle(.iconOnly)
                .font(.title3)
                .frame(maxWidth: .infinity, minHeight: 52)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
