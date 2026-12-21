import AppKit
import SwiftUI

struct PopoverHistoryRow: View {
    let item: RecentPayload
    @ObservedObject var model: AppModel
    @ObservedObject var history: ClipboardHistoryStore
    let onPreviewImage: (RecentPayload) -> Void

    @State private var hoveringPreview = false

    var body: some View {
        HStack(spacing: 8) {
            if item.isImage {
                Button {
                    if hoveringPreview {
                        hoveringPreview = false
                        NSCursor.pop()
                    }
                    onPreviewImage(item)
                } label: {
                    leadingVisual
                        .overlay {
                            if hoveringPreview {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.black.opacity(0.35))
                                    .overlay(
                                        Image(systemName: "plus.magnifyingglass")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.white)
                                    )
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(String(localized: "Open in Preview"))
                .onHover { hovering in
                    if hovering {
                        if !hoveringPreview {
                            hoveringPreview = true
                            NSCursor.pointingHand.push()
                        }
                    } else if hoveringPreview {
                        hoveringPreview = false
                        NSCursor.pop()
                    }
                }
                .onDisappear {
                    if hoveringPreview {
                        hoveringPreview = false
                        NSCursor.pop()
                    }
                }
            }

            Button {
                if item.isFile, let path = item.savedPath, FileManager.default.fileExists(atPath: path) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                } else {
                    model.write(item)
                }
            } label: {
                HStack(spacing: 8) {
                    if !item.isImage {
                        leadingVisual
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(rowTitle)
                            .font(item.isImage || item.isFile
                                  ? .system(.callout, weight: .medium)
                                  : .system(.callout, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(item.isFile ? .middle : .tail)
                            .foregroundStyle(.primary)
                        HStack(spacing: 5) {
                            Text(item.sender.isEmpty ? String(localized: "Device") : item.sender)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    (item.direction == "sent" ? Color.secondary : Color.accentColor).opacity(0.16),
                                    in: Capsule()
                                )
                                .foregroundStyle(item.direction == "sent" ? Color.secondary : Color.accentColor)
                            Text("·")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Text(Date(timeIntervalSince1970: TimeInterval(item.ts)), style: .relative)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                model.deleteRecent(id: item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(5)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Delete from all devices in group"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        .contextMenu {
            Button("Copy") { model.write(item) }
            if item.isImage {
                Button("Open in Preview") {
                    onPreviewImage(item)
                }
            }
            if item.isImage || item.isFile {
                Button("Save to Downloads") {
                    Task {
                        await model.saveImageToDownloads(
                            id: item.id,
                            filename: item.filename,
                            mime: item.mime,
                            savedPath: item.savedPath
                        )
                    }
                }
                Button("Save As…") {
                    Task {
                        await model.saveImageWithPanel(
                            id: item.id,
                            filename: item.filename,
                            mime: item.mime,
                            savedPath: item.savedPath
                        )
                    }
                }
            }
            Divider()
            Button("Delete from Group", role: .destructive) {
                model.deleteRecent(id: item.id)
            }
        }
    }

    @ViewBuilder
    private var leadingVisual: some View {
        if item.isImage {
            if let thumb = history.thumbnail(for: item.id) {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                    )
            } else {
                Image(systemName: "photo")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .onAppear {
                        model.loadThumbnailIfNeeded(id: item.id, savedPath: item.savedPath)
                    }
            }
        } else if item.isFile {
            Image(systemName: "doc.fill")
                .font(.callout)
                .foregroundStyle(Color.accentColor)
                .frame(width: 34, height: 34)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private var rowTitle: String {
        if item.isImage {
            return MediaFormatters.imageSummary(
                mime: item.mime,
                width: item.width,
                height: item.height,
                byteSize: item.byteSize
            )
        }
        if item.isFile {
            return (item.filename?.isEmpty == false) ? item.filename! : String(localized: "File")
        }
        let text = item.effectiveText.isEmpty ? item.text : item.effectiveText
        return text.replacingOccurrences(of: "\n", with: " ")
    }
}
