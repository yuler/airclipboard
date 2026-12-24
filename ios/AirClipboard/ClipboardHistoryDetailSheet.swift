import AirClipboardKit
import AVKit
import Photos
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

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var videoPlayer: AVPlayer?
    @State private var savingToPhotos = false
    @State private var photosBanner: String?
    @State private var photosBannerIsError = false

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
            } else {
                AppLanguage.text("File")
            }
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
            .onAppear {
                model.reconcileMediaIfNeeded(for: item)
                syncVideoPlayer()
            }
            .onChange(of: item.mediaFileName) { _, _ in
                syncVideoPlayer()
            }
            .onDisappear {
                videoPlayer?.pause()
            }
        }
        .presentationDetents([.fraction(0.88), .large])
        .presentationDragIndicator(.visible)
    }

    private func syncVideoPlayer() {
        guard item.isVideo, let url = mediaURL else {
            videoPlayer?.pause()
            videoPlayer = nil
            return
        }
        if (videoPlayer?.currentItem?.asset as? AVURLAsset)?.url != url {
            videoPlayer = AVPlayer(url: url)
        }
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
            if item.needsDownload {
                lanDownloadCard
            } else if item.isVideo, let url = mediaURL {
                downloadedVideoCard(url: url)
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
                let symbol = MediaEncoding.fileSymbolName(mime: item.mime, filename: item.filename)
                let tint: Color = item.isVideo ? .purple : (item.isArchive ? .orange : .indigo)
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(tint.opacity(0.14))
                        .frame(width: 72, height: 72)
                    Image(systemName: symbol)
                        .font(.largeTitle)
                        .foregroundStyle(tint)
                }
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

    private func downloadedVideoCard(url: URL) -> some View {
        VStack(spacing: 12) {
            if let videoPlayer {
                VideoPlayer(player: videoPlayer)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.filename ?? AppLanguage.text("Video"))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text("\(item.mime ?? "video/mp4") · \(byteSummary)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    saveVideoToPhotos(url: url)
                } label: {
                    if savingToPhotos {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Save to Photos", systemImage: "square.and.arrow.down")
                            .font(.subheadline.weight(.semibold))
                    }
                }
                .airGlassButton()
                .controlSize(.small)
                .disabled(savingToPhotos)
            }

            if let photosBanner {
                Text(photosBanner)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(photosBannerIsError ? .red : .green)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private var downloadedFileCard: some View {
        let symbol = MediaEncoding.fileSymbolName(mime: item.mime, filename: item.filename)
        let tint: Color = item.isArchive ? .orange : .indigo
        return HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(tint.opacity(0.14))
                    .frame(width: 52, height: 52)
                Image(systemName: symbol)
                    .font(.title2)
                    .foregroundStyle(tint)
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
                } else if item.kind == .file, let url = mediaURL {
                    ShareLink(item: url) { Label("Save / Share", systemImage: "square.and.arrow.up") }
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

    private func saveVideoToPhotos(url: URL) {
        guard !savingToPhotos else { return }
        savingToPhotos = true
        photosBanner = nil
        Task {
            defer { savingToPhotos = false }
            let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
            guard status == .authorized || status == .limited else {
                photosBannerIsError = true
                photosBanner = AppLanguage.text("Photos access denied. Enable it in Settings.")
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                return
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                }
                photosBannerIsError = false
                photosBanner = AppLanguage.text("Saved to Photos")
                model.showLiveToast(AppLanguage.text("Saved to Photos"))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                photosBannerIsError = true
                photosBanner = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}
