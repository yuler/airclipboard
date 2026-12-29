import AppKit
import SwiftUI

struct PopoverHistoryRow: View {
    let item: HistoryItem
    var now: Date = Date()
    var isCopied: Bool = false
    var isBroadcasting: Bool = false
    var isPaired: Bool = false
    var activeGroupName: String = "Group"
    @ObservedObject var model: AppModel
    @ObservedObject var history: ClipboardHistoryStore
    let onPreview: (HistoryItem) -> Void
    var onBroadcast: (HistoryItem) -> Void = { _ in }
    var onCopied: (UUID) -> Void = { _ in }
    var onDelete: (HistoryItem) -> Void = { _ in }

    @State private var isHovered = false
    @State private var hoveringPreview = false

    private var canPreview: Bool {
        item.isImage || (item.isFile && !item.sourceFileMissing && !item.needsLANDownload)
    }

    var body: some View {
        HStack(spacing: 8) {
            syncIndicator

            if canPreview && (item.isImage || item.isVideo) {
                Button {
                    if hoveringPreview {
                        hoveringPreview = false
                        NSCursor.pop()
                    }
                    onPreview(item)
                } label: {
                    leadingVisual
                        .overlay {
                            if hoveringPreview {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(Color.black.opacity(0.45))
                                    .overlay(
                                        Image(systemName: item.isVideo ? "play.fill" : "plus.magnifyingglass")
                                            .font(.system(size: 9, weight: .semibold))
                                            .foregroundStyle(.white)
                                    )
                            }
                        }
                }
                .buttonStyle(.plain)
                .help(item.isVideo ? String(localized: "Open Video") : String(localized: "Open in Preview"))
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
                copyItem()
            } label: {
                HStack(spacing: 8) {
                    if item.isFile && !item.isVideo {
                        leadingVisual
                    } else if !canPreview && (item.isImage || item.isVideo) {
                        leadingVisual
                    }
                    Text(isCopied ? String(localized: "Copied") : rowTitle)
                        .font(.callout)
                        .lineLimit(1)
                        .truncationMode(item.isFile ? .middle : .tail)
                        .foregroundStyle(isCopied ? Color.accentColor : (item.sourceFileMissing ? .secondary : .primary))

                    Spacer(minLength: 4)

                    if isBroadcasting {
                        ProgressView()
                            .controlSize(.mini)
                    } else if isHovered && isPaired && !item.isSynced && item.canBroadcast {
                        Button {
                            onBroadcast(item)
                        } label: {
                            Image(systemName: "arrow.up.right.circle.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(Color.accentColor)
                        }
                        .buttonStyle(.plain)
                        .help(String(localized: "Broadcast to \(activeGroupName)"))
                    } else {
                        let relativeTime = MediaFormatters.compactRelativeTime(
                            from: Int64(item.timestamp.timeIntervalSince1970),
                            now: now
                        )
                        if !relativeTime.isEmpty {
                            Text(relativeTime)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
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
                copyItem()
            }
            if canPreview {
                Button(item.isImage ? "Open in Preview" : "Open") {
                    onPreview(item)
                }
            }
            if item.isFile, let path = item.imagePath, FileManager.default.fileExists(atPath: path) {
                Button("Reveal in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                }
            }
            if item.isImage || (item.isFile && !item.sourceFileMissing && !item.needsLANDownload) {
                Button("Save to Downloads") {
                    Task {
                        if let remoteID = item.remoteID {
                            await model.saveImageToDownloads(
                                id: remoteID,
                                filename: item.filename,
                                mime: item.mime,
                                savedPath: item.imagePath
                            )
                        } else {
                            await model.saveLocalHistoryItemToDownloads(item, store: history)
                        }
                    }
                }
                Button("Save As…") {
                    Task {
                        if let remoteID = item.remoteID {
                            await model.saveImageWithPanel(
                                id: remoteID,
                                filename: item.filename,
                                mime: item.mime,
                                savedPath: item.imagePath
                            )
                        } else {
                            await model.saveLocalHistoryItemWithPanel(item, store: history)
                        }
                    }
                }
            }
            if isPaired && item.canBroadcast {
                Button(item.isSynced ? "Re-broadcast to \(activeGroupName)" : "Broadcast to \(activeGroupName)") {
                    onBroadcast(item)
                }
            }
            Divider()
            Button(item.isSynced ? "Delete from Group" : "Delete", role: .destructive) {
                onDelete(item)
            }
        }
    }

    private func copyItem() {
        if item.needsLANDownload, let remoteID = item.remoteID {
            Task { _ = await model.downloadRecentFile(id: remoteID) }
            return
        }
        if let remoteID = item.remoteID {
            Task {
                let ok = await model.writeRecentAndWait(id: remoteID)
                if !ok {
                    history.writeToPasteboard(item)
                }
                onCopied(item.id)
            }
        } else {
            history.writeToPasteboard(item)
            onCopied(item.id)
        }
    }

    @ViewBuilder
    private var syncIndicator: some View {
        if item.isSynced {
            Image(systemName: item.isLocal ? "arrow.up" : "arrow.down.left")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(item.isLocal ? Color.green : Color.accentColor)
                .frame(width: 12)
                .help(String(localized: "Synced · \(activeGroupName)"))
        } else {
            Circle()
                .fill(Color.secondary.opacity(0.45))
                .frame(width: 5, height: 5)
                .frame(width: 12)
                .help(String(localized: "Local only"))
        }
    }

    @ViewBuilder
    private var leadingVisual: some View {
        if item.isImage {
            if let img = history.image(for: item) ?? history.thumbnail(for: item.remoteID) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 22, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .frame(width: 22, height: 20)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .onAppear {
                        if let remoteID = item.remoteID {
                            model.loadThumbnailIfNeeded(id: remoteID, savedPath: item.imagePath)
                        }
                    }
            }
        } else if item.isVideo {
            if let thumb = history.videoThumbnail(for: item) {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 24, height: 20)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
                    )
            } else {
                Image(systemName: "film")
                    .font(.system(size: 10))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 24, height: 20)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
        } else if item.isFile {
            if let icon = FileMetadataHelper.fileIcon(path: item.imagePath, filename: item.filename, mime: item.mime) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 18, height: 18)
            } else {
                Image(systemName: FileMetadataHelper.sfSymbolName(mime: item.mime, filename: item.filename))
                    .font(.system(size: 10))
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 20, height: 20)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            }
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
        return item.summaryTitle
    }
}
