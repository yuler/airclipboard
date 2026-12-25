import AppKit
import SwiftUI

struct PopoverHistoryRow: View {
    let item: RecentPayload
    var now: Date = Date()
    var isCopied: Bool = false
    @ObservedObject var model: AppModel
    @ObservedObject var history: ClipboardHistoryStore
    let onPreviewImage: (RecentPayload) -> Void
    var onCopied: (String) -> Void = { _ in }

    @State private var isHovered = false
    @State private var hoveringPreview = false

    private var isSent: Bool { item.direction == "sent" }

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: isSent ? "arrow.up" : "arrow.down.left")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isSent ? Color.secondary : Color.accentColor)
                .frame(width: 12)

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
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.black.opacity(0.4))
                                    .overlay(
                                        Image(systemName: "plus.magnifyingglass")
                                            .font(.system(size: 9, weight: .semibold))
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
                    onCopied(item.id)
                }
            } label: {
                HStack(spacing: 8) {
                    if item.isFile {
                        leadingVisual
                    }
                    Text(isCopied ? String(localized: "Copied") : rowTitle)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(item.isFile ? .middle : .tail)
                        .foregroundStyle(isCopied ? Color.accentColor : .primary)

                    Spacer(minLength: 4)

                    let relativeTime = MediaFormatters.compactRelativeTime(from: item.ts, now: now)
                    if !relativeTime.isEmpty {
                        Text(relativeTime)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            isCopied
                ? Color.accentColor.opacity(0.14)
                : (isHovered ? Color.primary.opacity(0.06) : Color.clear),
            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
        )
        .onHover { hovering in
            isHovered = hovering
        }
        .contextMenu {
            Button("Copy") {
                model.write(item)
                onCopied(item.id)
            }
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
                    .frame(width: 20, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 20, height: 20)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .onAppear {
                        model.loadThumbnailIfNeeded(id: item.id, savedPath: item.savedPath)
                    }
            }
        } else if item.isFile {
            Image(systemName: "doc.fill")
                .font(.system(size: 10))
                .foregroundStyle(Color.accentColor)
                .frame(width: 20, height: 20)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
        }
    }

    private var rowTitle: String {
        if item.isImage {
            return MediaFormatters.compactImageSummary(
                filename: item.filename,
                mime: item.mime,
                width: item.width,
                height: item.height,
                byteSize: item.byteSize
            )
        }
        if item.isFile {
            return MediaFormatters.compactFileSummary(
                filename: item.filename,
                byteSize: item.byteSize
            )
        }
        let text = item.effectiveText.isEmpty ? item.text : item.effectiveText
        return text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}
