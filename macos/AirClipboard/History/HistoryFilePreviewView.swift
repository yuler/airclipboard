import AppKit
import SwiftUI

struct HistoryRowBadge: View {
    let item: HistoryItem
    let isSelected: Bool

    var body: some View {
        if item.sourceFileMissing {
            pillBadge(String(localized: "Missing"), color: .orange)
        } else if item.isFile && item.isOversizedForBroadcast {
            pillBadge(">1 GB", color: .orange)
        } else if item.isFile && item.isLANOnly {
            pillBadge("LAN", color: .blue)
        } else if item.queued && item.isLocal {
            pillBadge(String(localized: "Queued"), color: .orange)
        }
    }

    private func pillBadge(_ label: String, color: Color) -> some View {
        Text(label)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 4.5)
            .padding(.vertical, 1.5)
            .background(
                (isSelected ? Color.primary.opacity(0.14) : color.opacity(0.16)),
                in: Capsule()
            )
            .foregroundStyle(isSelected ? Color.primary : color)
    }
}

struct HistoryRowLeadingVisual: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var model: AppModel
    let item: HistoryItem
    let isSelected: Bool

    var body: some View {
        switch item.kind {
        case .image:
            if let img = store.image(for: item) ?? store.thumbnail(for: item.remoteID) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 22, height: 22)
                    .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                    )
            } else {
                iconBox(systemName: "photo")
                    .onAppear {
                        if let remoteID = item.remoteID {
                            model.loadThumbnailIfNeeded(id: remoteID, savedPath: item.imagePath)
                        }
                    }
            }
        case .file:
            if item.isVideo {
                if let thumb = store.videoThumbnail(for: item) {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                        .frame(width: 22, height: 22)
                        .clipShape(RoundedRectangle(cornerRadius: 4.5, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                        )
                } else {
                    iconBox(systemName: "film")
                }
            } else if let icon = FileMetadataHelper.fileIcon(path: item.imagePath, filename: item.filename, mime: item.mime) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 22, height: 22)
            } else {
                iconBox(systemName: FileMetadataHelper.sfSymbolName(mime: item.mime, filename: item.filename))
            }
        case .text:
            iconBox(systemName: item.isURL ? "link" : "doc.text")
        }
    }

    private func iconBox(systemName: String) -> some View {
        Image(systemName: systemName)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(isSelected ? Color.primary : Color.secondary)
            .frame(width: 22, height: 22)
    }
}

struct HistoryFilePreviewView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var model: AppModel
    let item: HistoryItem
    let onPreview: (HistoryItem) -> Void

    @State private var downloadingRemoteID: String?
    @State private var downloadError: (id: String, message: String)?
    @State private var hoveringPlay = false

    private var localPath: String? {
        guard let path = item.imagePath, !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    var body: some View {
        VStack(spacing: 10) {
            if item.isVideo {
                videoCoverView(canOpen: localPath != nil)
            } else {
                nonVideoVisual
                Text(item.filename ?? String(localized: "File"))
                    .font(.callout.weight(.semibold))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 12)
            }

            if item.needsLANDownload, let remoteID = item.remoteID {
                lanDownloadSection(remoteID: remoteID)
            } else if item.sourceFileMissing {
                Label(
                    String(localized: "Original file was moved or deleted."),
                    systemImage: "exclamationmark.triangle.fill"
                )
                .font(.caption)
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
            }

            if item.isOversizedForBroadcast {
                Label(
                    String(localized: "Files over 1 GB stay local and cannot be broadcast."),
                    systemImage: "info.circle"
                )
                .font(.caption2)
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var nonVideoVisual: some View {
        if let icon = FileMetadataHelper.fileIcon(
            path: localPath,
            filename: item.filename,
            mime: item.mime
        ) {
            Image(nsImage: icon)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(width: 64, height: 64)
                .opacity(item.sourceFileMissing ? 0.5 : 1)
        } else {
            Image(systemName: FileMetadataHelper.sfSymbolName(mime: item.mime, filename: item.filename))
                .font(.system(size: 44))
                .foregroundStyle(item.sourceFileMissing ? Color.secondary : Color.accentColor)
        }
    }

    private func videoCoverView(canOpen: Bool) -> some View {
        Button {
            if canOpen { onPreview(item) }
        } label: {
            ZStack {
                if let thumb = store.videoThumbnail(for: item) {
                    Image(nsImage: thumb)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(maxWidth: 320, maxHeight: 196)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 240, height: 150)
                        .overlay(
                            Image(systemName: "film")
                                .font(.system(size: 32))
                                .foregroundStyle(.tertiary)
                        )
                }
                if canOpen {
                    Circle()
                        .fill(.black.opacity(hoveringPlay ? 0.65 : 0.48))
                        .frame(width: 48, height: 48)
                        .overlay(
                            Image(systemName: "play.fill")
                                .font(.system(size: 20, weight: .semibold))
                                .foregroundStyle(.white)
                                .offset(x: 1.5)
                        )
                        .shadow(color: .black.opacity(0.3), radius: 8, y: 2)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if let dur = item.formattedDuration {
                    Text(dur)
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.black.opacity(0.72), in: Capsule())
                        .padding(7)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .onHover { hoveringPlay = $0 }
        .help(canOpen ? String(localized: "Play video (⌘O)") : "")
    }

    private func lanDownloadSection(remoteID: String) -> some View {
        let isDownloading = downloadingRemoteID == remoteID
        return VStack(spacing: 6) {
            Button {
                guard !isDownloading else { return }
                downloadingRemoteID = remoteID
                downloadError = nil
                Task {
                    let result = await model.downloadRecentFile(id: remoteID)
                    if downloadingRemoteID == remoteID {
                        downloadingRemoteID = nil
                    }
                    if case .failure(let err) = result {
                        downloadError = (remoteID, AppModel.errorMessage(err))
                    }
                }
            } label: {
                HStack(spacing: 6) {
                    if isDownloading {
                        ProgressView()
                            .controlSize(.mini)
                        Text("Downloading…")
                    } else {
                        Image(systemName: "arrow.down.circle.fill")
                        Text("Download (LAN)")
                    }
                }
            }
            .controlSize(.small)
            .buttonStyle(.borderedProminent)
            .disabled(isDownloading)

            if let err = downloadError, err.id == remoteID {
                Text(err.message)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
            }
        }
    }
}
