import AirClipboardKit
import SwiftUI
import UIKit

struct HistorySelectionBatchBar: View {
    let selectedCount: Int
    let onStar: () -> Void
    let onArchive: () -> Void
    let onDelete: () -> Void
    var isArchiveFilter: Bool = false

    var body: some View {
        HStack(spacing: 12) {
            batchButton(
                title: String(localized: "Star (\(selectedCount))"),
                systemImage: "star.fill",
                tint: .orange,
                action: onStar
            )

            batchButton(
                title: isArchiveFilter
                    ? String(localized: "Unarchive (\(selectedCount))")
                    : String(localized: "Archive (\(selectedCount))"),
                systemImage: isArchiveFilter ? "tray.and.arrow.up" : "archivebox",
                tint: .indigo,
                action: onArchive
            )

            batchButton(
                title: String(localized: "Delete (\(selectedCount))"),
                systemImage: "trash",
                tint: .red,
                action: onDelete
            )
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .airGlassSurface(in: Capsule())
        .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        .disabled(selectedCount == 0)
        .opacity(selectedCount == 0 ? 0.55 : 1)
    }

    private func batchButton(
        title: String,
        systemImage: String,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: systemImage)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(tint)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
    }
}

struct ClipboardHistoryRow: View {
    let item: ClipboardHistoryItem
    let isHighlighted: Bool
    let isSelecting: Bool
    let isSelected: Bool
    let busy: Bool
    let onTap: () -> Void
    let onLongPress: () -> Void
    let onSend: () -> Void
    let onToggleStar: () -> Void
    let onToggleArchive: () -> Void
    let onDelete: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            if isSelecting {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary.opacity(0.5))
                    .transition(.scale.combined(with: .opacity))
            }

            mediaLeadingBadge

            VStack(alignment: .leading, spacing: 3) {
                Text(item.previewText)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)

                HStack(spacing: 4) {
                    Image(systemName: item.source.symbolName)
                    Text(item.deviceName ?? item.source.localizedLabel)
                    Text("·")
                    Text(item.timestamp, format: .relative(presentation: .numeric))
                    if isHighlighted {
                        Text("·")
                        Text("New")
                            .foregroundStyle(Color.accentColor)
                            .fontWeight(.semibold)
                    }
                    if item.isStarred {
                        Image(systemName: "star.fill")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onLongPressGesture(minimumDuration: 0.45, perform: onLongPress)
        .listRowBackground(rowBackground)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if !isSelecting {
                Button(role: .destructive, action: onDelete) {
                    Label("Delete", systemImage: "trash")
                }

                Button(action: onToggleArchive) {
                    Label(
                        item.isArchived ? "Unarchive" : "Archive",
                        systemImage: item.isArchived ? "tray.and.arrow.up" : "archivebox"
                    )
                }
                .tint(.indigo)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            if !isSelecting {
                Button(action: onToggleStar) {
                    Label(
                        item.isStarred ? "Unstar" : "Star",
                        systemImage: item.isStarred ? "star.slash" : "star.fill"
                    )
                }
                .tint(.orange)

                Button(action: onSend) {
                    Label("Send", systemImage: "paperplane.fill")
                }
                .tint(.blue)
                .disabled(busy)
            }
        }
    }

    @ViewBuilder
    private var mediaLeadingBadge: some View {
        switch item.kind {
        case .text:
            EmptyView()
        case .image:
            if let data = AirClipboardService.history.mediaData(for: item),
               let uiImage = UIImage(data: data) {
                Image(uiImage: uiImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 38, height: 38)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.accentColor.opacity(0.14))
                        .frame(width: 38, height: 38)
                    Image(systemName: "photo")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
        case .file:
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.indigo.opacity(0.14))
                    .frame(width: 38, height: 38)
                Image(systemName: "doc.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.indigo)
            }
        }
    }

    private var rowBackground: Color {
        if isSelecting && isSelected {
            return Color.accentColor.opacity(0.12)
        }
        if isHighlighted {
            return Color.accentColor.opacity(0.08)
        }
        return Color(.secondarySystemGroupedBackground)
    }
}

extension ClipboardHistoryItem {
    var previewText: String {
        switch kind {
        case .text:
            return text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        case .image:
            var parts: [String] = [filename ?? String(localized: "Image")]
            if let w = width, let h = height, w > 0, h > 0 {
                parts.append("\(w)×\(h)")
            }
            if let bytes = byteSize, bytes > 0 {
                parts.append(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary))
            }
            return parts.joined(separator: " · ")
        case .file:
            var parts: [String] = [filename ?? String(localized: "File")]
            if let bytes = byteSize, bytes > 0 {
                parts.append(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary))
            }
            return parts.joined(separator: " · ")
        }
    }
}

extension ClipboardHistorySource {
    var symbolName: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .pushed: "arrow.up.circle"
        case .pulled: "arrow.down.circle"
        case .shared: "square.and.arrow.up"
        }
    }

    var localizedLabel: String {
        switch self {
        case .clipboard: String(localized: "Clipboard")
        case .pushed: String(localized: "Pushed")
        case .pulled: String(localized: "Pulled")
        case .shared: String(localized: "Shared")
        }
    }

    var directionVerb: String {
        switch self {
        case .clipboard: String(localized: "Copied")
        case .pushed: String(localized: "Sent")
        case .pulled: String(localized: "Received")
        case .shared: String(localized: "Shared")
        }
    }
}
