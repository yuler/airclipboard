import AirClipboardKit
import QuickLook
import SwiftUI
import UIKit

// Inline media player cards (`InlineVideoPlayerCard`, `InlineAudioPlayerCard`) and `DocumentOpenInPresenter` live in `DocumentInteractionViews.swift`.

struct ClipboardHistoryDetailSheet: View {
    let item: ClipboardHistoryItem
    let routeSummary: String?
    let isBusy: Bool
    let onCopy: () -> Void
    let onSend: () -> Void
    let onToggleStar: () -> Void
    let onToggleArchive: () -> Void
    let onDelete: () -> Void

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var quickLookURL: URL?
    @State private var openInRequest: OpenInRequest?

    private var downloadState: BlobDownloadState {
        model.blobDownloadState(for: item.id)
    }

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
        case .file:
            if item.isVideo {
                if let duration = item.duration, duration > 0 {
                    "\(AppLanguage.text("Video")) · \(MediaEncoding.formatDuration(duration))"
                } else {
                    AppLanguage.text("Video")
                }
            } else if item.isAudio {
                if let duration = item.duration, duration > 0 {
                    "\(AppLanguage.text("Audio")) · \(MediaEncoding.formatDuration(duration))"
                } else {
                    AppLanguage.text("Audio")
                }
            } else {
                AppLanguage.text("File")
            }
        }
    }

    private var mediaURL: URL? {
        AirClipboardService.history.mediaURL(for: item)
    }

    private var shareURL: URL? {
        AirClipboardService.history.shareableMediaURL(for: item) ?? mediaURL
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
                if let url = shareURL {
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
            .quickLookPreview($quickLookURL)
            .background(DocumentOpenInPresenter(request: $openInRequest))
            .onAppear {
                model.reconcileMediaIfNeeded(for: item)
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

                if item.lanOnly {
                    Text("LAN only")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.blue)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.blue.opacity(0.14), in: Capsule())
                } else if let routeSummary {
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
                    ZStack(alignment: .bottomTrailing) {
                        Image(uiImage: uiImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 360)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                        if shareURL != nil {
                            Image(systemName: "arrow.up.left.and.arrow.down.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(7)
                                .background(.black.opacity(0.55), in: Circle())
                                .padding(8)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        if let url = shareURL {
                            quickLookURL = url
                        }
                    }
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
            if item.needsDownload {
                lanDownloadCard
            } else if item.isVideo, let url = mediaURL {
                InlineVideoPlayerCard(
                    url: url,
                    filename: item.filename ?? AppLanguage.text("Video"),
                    subtitle: "\(item.mime ?? "video/mp4") · \(byteSummary)",
                    onSavedToast: { model.showLiveToast($0) }
                )
            } else if item.isAudio, let url = mediaURL {
                InlineAudioPlayerCard(
                    url: url,
                    filename: item.filename ?? AppLanguage.text("Audio"),
                    mime: item.mime,
                    subtitle: "\(item.mime ?? "audio/mpeg") · \(byteSummary)",
                    onPreviewQuickLook: {
                        if let preview = shareURL {
                            quickLookURL = preview
                        }
                    }
                )
            } else {
                downloadedFileCard
            }
        }
    }

    private var lanDownloadCard: some View {
        VStack(spacing: 14) {
            if let thumb = MediaEncoding.thumbnailImage(fromBase64: item.thumbnailBase64) {
                ZStack {
                    Image(uiImage: thumb)
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: 220)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    if item.isVideo {
                        Image(systemName: "play.circle.fill")
                            .font(.system(size: 44))
                            .foregroundStyle(.white.opacity(0.9))
                            .shadow(radius: 4)
                    }
                }
            } else {
                FileTypeBadgeView(mime: item.mime, filename: item.filename, size: .large)
            }

            VStack(spacing: 4) {
                Text(item.filename ?? AppLanguage.text("File"))
                    .font(.headline)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                Text("\(item.mime ?? "application/octet-stream") · \(byteSummary)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if downloadState.isDownloading {
                VStack(spacing: 8) {
                    ProgressView(value: downloadState.progress)
                        .progressViewStyle(.linear)
                    HStack {
                        Text("\(Int((downloadState.progress * 100).rounded()))%")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Cancel", role: .cancel) {
                            model.cancelBlobDownload(for: item.id)
                        }
                        .font(.caption.weight(.semibold))
                    }
                }
                .padding(.top, 4)
            } else {
                Button {
                    model.downloadBlob(for: item)
                } label: {
                    Label("Download over LAN", systemImage: "arrow.down.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .airGlassProminentButton()
                .controlSize(.large)
            }

            if let error = downloadState.error {
                HStack(spacing: 8) {
                    Image(systemName: "wifi.exclamationmark")
                        .foregroundStyle(.red)
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private var downloadedFileCard: some View {
        Button {
            if let url = shareURL {
                quickLookURL = url
            }
        } label: {
            VStack(spacing: 12) {
                HStack(spacing: 14) {
                    FileTypeBadgeView(mime: item.mime, filename: item.filename, size: .medium)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(item.filename ?? AppLanguage.text("File"))
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        Text("\(item.mime ?? "application/octet-stream") · \(byteSummary)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }

                if shareURL != nil {
                    HStack(spacing: 6) {
                        Image(systemName: "eye")
                            .font(.caption.weight(.semibold))
                        Text("Tap to preview")
                            .font(.caption.weight(.semibold))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
            }
            .padding(14)
            .background(
                Color(.secondarySystemGroupedBackground),
                in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .disabled(shareURL == nil)
    }

    private var actionDock: some View {
        HStack(spacing: 12) {
            Group {
                if item.needsDownload {
                    Button {
                        model.downloadBlob(for: item)
                    } label: {
                        Label("Download", systemImage: "arrow.down.circle")
                    }
                    .disabled(downloadState.isDownloading)
                } else if item.kind == .file, let url = shareURL {
                    Button {
                        openInRequest = OpenInRequest(url: url)
                    } label: {
                        Label("Open in…", systemImage: "arrow.up.forward.app")
                    }
                } else {
                    Button(action: onCopy) { Label("Copy", systemImage: "doc.on.doc") }
                }
            }
            .airGlassProminentButton()
            .controlSize(.large)
            .font(.callout.bold())
            .lineLimit(1)

            HStack(spacing: 0) {
                action("Send", "paperplane", onSend).disabled(isBusy || item.needsDownload)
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
