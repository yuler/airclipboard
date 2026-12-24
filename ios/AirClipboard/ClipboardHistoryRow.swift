import AirClipboardKit
import SwiftUI
import UIKit

struct ClipboardHistoryRow: View {
    let item: ClipboardHistoryItem
    var showTextBadge = false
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

    @Environment(AppModel.self) private var model

    private var downloadState: BlobDownloadState {
        model.blobDownloadState(for: item.id)
    }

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
                HStack(spacing: 5) {
                    Text(item.previewText)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    if item.lanOnly {
                        Text("LAN")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.blue)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1.5)
                            .background(Color.blue.opacity(0.14), in: Capsule())
                    }
                }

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

            if item.needsDownload && !isSelecting {
                if downloadState.isDownloading {
                    ProgressView()
                        .controlSize(.small)
                } else {
                    Image(systemName: "arrow.down.circle")
                        .font(.body)
                        .foregroundStyle(Color.accentColor)
                }
            }
        }
        .frame(minHeight: 46)
        .listRowInsets(EdgeInsets(top: 12, leading: 15, bottom: 12, trailing: 15))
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
                .disabled(busy || item.needsDownload)
            }
        }
    }

    @ViewBuilder
    private var mediaLeadingBadge: some View {
        switch item.kind {
        case .text:
            if showTextBadge {
                Image(systemName: item.text.hasPrefix("http") || item.text.hasPrefix("www.") ? "link" : "doc.on.clipboard")
                    .foregroundStyle(.tint)
                    .frame(width: 36, height: 36)
                    .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            }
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
            if item.isVideo, let thumb = MediaEncoding.thumbnailImage(fromBase64: item.thumbnailBase64) {
                ZStack {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 38)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    Image(systemName: "play.fill")
                        .font(.caption2)
                        .foregroundStyle(.white)
                        .padding(4)
                        .background(.black.opacity(0.55), in: Circle())
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                )
            } else {
                let symbol = MediaEncoding.fileSymbolName(mime: item.mime, filename: item.filename)
                let tint: Color = item.isVideo ? .purple : (item.isArchive ? .orange : .indigo)
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(tint.opacity(0.14))
                        .frame(width: 38, height: 38)
                    Image(systemName: symbol)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(tint)
                }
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
            var parts: [String] = [filename ?? AppLanguage.text("Image")]
            if let w = width, let h = height, w > 0, h > 0 {
                parts.append("\(w)×\(h)")
            }
            if let bytes = byteSize, bytes > 0 {
                parts.append(ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .binary))
            }
            return parts.joined(separator: " · ")
        case .file:
            var parts: [String] = [filename ?? AppLanguage.text("File")]
            if isVideo, let duration, duration > 0 {
                parts.append(MediaEncoding.formatDuration(duration))
            }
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
        case .clipboard: AppLanguage.text("Clipboard")
        case .pushed: AppLanguage.text("Pushed")
        case .pulled: AppLanguage.text("Pulled")
        case .shared: AppLanguage.text("Shared")
        }
    }

    var directionVerb: String {
        switch self {
        case .clipboard: AppLanguage.text("Copied")
        case .pushed: AppLanguage.text("Sent")
        case .pulled: AppLanguage.text("Received")
        case .shared: AppLanguage.text("Shared")
        }
    }
}
