import AppKit
import SwiftUI

struct HistoryRowBadge: View {
    let item: HistoryItem
    let isSelected: Bool

    var body: some View {
        if item.sourceFileMissing {
            pillBadge(String(localized: "Missing"), color: .orange)
        } else if item.isFile && item.isOversizedForBroadcast {
            pillBadge(">100 MB", color: .orange)
        } else if item.isFile && item.isLANOnly {
            pillBadge("LAN", color: .blue)
        }
    }

    private func pillBadge(_ label: String, color: Color) -> some View {
        Text(label)
            .font(.system(size: 9, weight: .semibold))
            .padding(.horizontal, 4)
            .padding(.vertical, 1)
            .background(
                (isSelected ? Color.white.opacity(0.22) : color.opacity(0.16)),
                in: Capsule()
            )
            .foregroundStyle(isSelected ? Color.white : color)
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
                    .frame(width: 42, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(isSelected ? Color.white.opacity(0.4) : Color.primary.opacity(0.12), lineWidth: 0.75)
                    )
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 15))
                    .frame(width: 42, height: 32)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(isSelected ? .white : .secondary)
                    .onAppear {
                        if let remoteID = item.remoteID {
                            model.loadThumbnailIfNeeded(id: remoteID, savedPath: item.imagePath)
                        }
                    }
            }
        case .file:
            if item.isVideo {
                ZStack(alignment: .bottomTrailing) {
                    if let thumb = store.videoThumbnail(for: item) {
                        Image(nsImage: thumb)
                            .resizable()
                            .aspectRatio(contentMode: .fill)
                            .frame(width: 42, height: 32)
                            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .strokeBorder(isSelected ? Color.white.opacity(0.4) : Color.primary.opacity(0.12), lineWidth: 0.75)
                            )
                    } else {
                        Image(systemName: "film")
                            .font(.system(size: 14))
                            .frame(width: 42, height: 32)
                            .background(
                                (isSelected ? Color.white.opacity(0.2) : Color.primary.opacity(0.08)),
                                in: RoundedRectangle(cornerRadius: 5, style: .continuous)
                            )
                            .foregroundStyle(isSelected ? .white : .secondary)
                    }
                    if let dur = item.formattedDuration {
                        Text(dur)
                            .font(.system(size: 8.5, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white)
                            .padding(.horizontal, 3)
                            .padding(.vertical, 1)
                            .background(Color.black.opacity(0.72), in: RoundedRectangle(cornerRadius: 3, style: .continuous))
                            .padding(2)
                    }
                }
            } else if let icon = FileMetadataHelper.fileIcon(path: item.imagePath, filename: item.filename, mime: item.mime) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 30, height: 30)
            } else {
                Image(systemName: FileMetadataHelper.sfSymbolName(mime: item.mime, filename: item.filename))
                    .font(.system(size: 15))
                    .frame(width: 30, height: 30)
                    .background(
                        (isSelected ? Color.white.opacity(0.2) : Color.accentColor.opacity(0.12)),
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                    .foregroundStyle(isSelected ? .white : Color.accentColor)
            }
        case .text:
            EmptyView()
        }
    }
}

struct HistoryFilePreviewView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var model: AppModel
    let item: HistoryItem
    let onPreview: (HistoryItem) -> Void

    @State private var downloadingRemoteID: String?
    @State private var downloadError: (id: String, message: String)?

    private var localPath: String? {
        guard let path = item.imagePath, !path.isEmpty,
              FileManager.default.fileExists(atPath: path) else { return nil }
        return path
    }

    var body: some View {
        VStack(spacing: 10) {
            if item.isVideo {
                videoCoverView(canOpen: localPath != nil)
            } else if let icon = FileMetadataHelper.fileIcon(
                path: localPath,
                filename: item.filename,
                mime: item.mime
            ) {
                Image(nsImage: icon)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 56, height: 56)
                    .opacity(item.sourceFileMissing ? 0.5 : 1)
            } else {
                Image(systemName: FileMetadataHelper.sfSymbolName(mime: item.mime, filename: item.filename))
                    .font(.system(size: 40))
                    .foregroundStyle(item.sourceFileMissing ? Color.secondary : Color.accentColor)
            }

            Text(item.filename ?? String(localized: "File"))
                .font(.headline)
                .lineLimit(2)
                .multilineTextAlignment(.center)

            subtitleView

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
            } else if let path = localPath {
                HStack(spacing: 8) {
                    Button {
                        onPreview(item)
                    } label: {
                        Label("Open (⌘O)", systemImage: item.isVideo ? "play.fill" : "arrow.up.forward.square")
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderedProminent)

                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                    } label: {
                        Label("Reveal in Finder", systemImage: "folder")
                    }
                    .controlSize(.small)
                    .buttonStyle(.bordered)
                }
            }

            if item.isOversizedForBroadcast {
                Label(
                    String(localized: "Files over 100 MB stay local and cannot be broadcast."),
                    systemImage: "info.circle"
                )
                .font(.caption2)
                .foregroundStyle(.orange)
                .multilineTextAlignment(.center)
                .padding(.top, 2)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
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
                        .frame(maxWidth: 280, maxHeight: 170)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                } else {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.08))
                        .frame(width: 240, height: 140)
                        .overlay(
                            Image(systemName: "film")
                                .font(.system(size: 32))
                                .foregroundStyle(.tertiary)
                        )
                }
                if canOpen {
                    Image(systemName: "play.circle.fill")
                        .font(.system(size: 38))
                        .foregroundStyle(.white.opacity(0.92))
                        .shadow(color: .black.opacity(0.45), radius: 6, y: 2)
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
                        .padding(6)
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .help(canOpen ? String(localized: "Open video (⌘O)") : "")
    }

    @ViewBuilder
    private var subtitleView: some View {
        let parts: [String] = {
            var p: [String] = []
            if let dur = item.formattedDuration { p.append(dur) }
            if let dim = item.dimensionsLabel { p.append(dim) }
            if let size = item.formattedByteSize { p.append(size) }
            if let mime = item.mime, !mime.isEmpty, !item.isVideo { p.append(mime) }
            return p
        }()
        if !parts.isEmpty {
            Text(parts.joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func lanDownloadSection(remoteID: String) -> some View {
        let isDownloading = downloadingRemoteID == remoteID
        return VStack(spacing: 6) {
            Label("LAN only", systemImage: "wifi")
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.blue.opacity(0.14), in: Capsule())
                .foregroundStyle(.blue)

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
