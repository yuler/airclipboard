import AirClipboardKit
import AVFoundation
import AVKit
import Observation
import Photos
import SwiftUI
import UIKit

/// One-shot trigger for presenting `UIDocumentInteractionController` from SwiftUI.
struct OpenInRequest: Equatable {
    let id = UUID()
    let url: URL
}

/// Presents the system "Open In..." menu (`UIDocumentInteractionController`) for a local file URL.
/// Falls back automatically to `presentOptionsMenu` when no third-party app registers for the file's UTI.
struct DocumentOpenInPresenter: UIViewControllerRepresentable {
    @Binding var request: OpenInRequest?

    func makeCoordinator() -> Coordinator {
        Coordinator(request: $request)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        let controller = UIViewController()
        controller.view.backgroundColor = .clear
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {
        context.coordinator.requestBinding = $request
        guard let req = request, context.coordinator.lastHandledID != req.id else { return }
        context.coordinator.lastHandledID = req.id
        Task { @MainActor in
            context.coordinator.present(url: req.url, from: uiViewController)
        }
    }

    @MainActor
    final class Coordinator: NSObject, @MainActor UIDocumentInteractionControllerDelegate {
        var requestBinding: Binding<OpenInRequest?>
        var lastHandledID: UUID?
        private var interactionController: UIDocumentInteractionController?
        private weak var presenter: UIViewController?

        init(request: Binding<OpenInRequest?>) {
            self.requestBinding = request
        }

        func present(url: URL, from viewController: UIViewController) {
            let host = viewController.parent ?? viewController
            presenter = host

            let docController = UIDocumentInteractionController(url: url)
            docController.delegate = self
            interactionController = docController

            let bounds = host.view.bounds
            let anchorRect = CGRect(
                x: bounds.midX,
                y: max(bounds.height - 24, 1),
                width: 1,
                height: 1
            )

            let opened = docController.presentOpenInMenu(from: anchorRect, in: host.view, animated: true)
            if !opened {
                let showedOptions = docController.presentOptionsMenu(from: anchorRect, in: host.view, animated: true)
                if !showedOptions {
                    clearPresentation()
                }
            }
        }

        private func clearPresentation() {
            interactionController = nil
            requestBinding.wrappedValue = nil
        }

        func documentInteractionControllerViewControllerForPreview(
            _ controller: UIDocumentInteractionController
        ) -> UIViewController {
            presenter ?? UIViewController()
        }

        func documentInteractionControllerDidDismissOpenInMenu(_ controller: UIDocumentInteractionController) {
            clearPresentation()
        }

        func documentInteractionControllerDidDismissOptionsMenu(_ controller: UIDocumentInteractionController) {
            clearPresentation()
        }
    }
}

/// Manages an `AVPlayer` for inline audio playback inside `ClipboardHistoryDetailSheet`.
@MainActor
@Observable
final class InlineAudioPlayerController {
    private(set) var isPlaying = false
    private(set) var currentTime: Double = 0
    private(set) var duration: Double = 0
    private(set) var playbackFailed = false
    var isScrubbing = false

    private var player: AVPlayer?
    private var loadedURL: URL?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?

    func load(url: URL) {
        guard loadedURL != url else { return }
        stop()
        loadedURL = url
        playbackFailed = false
        currentTime = 0
        duration = 0

        let asset = AVURLAsset(url: url)
        let item = AVPlayerItem(asset: asset)
        let avPlayer = AVPlayer(playerItem: item)
        player = avPlayer

        timeObserver = avPlayer.addPeriodicTimeObserver(
            forInterval: CMTime(seconds: 0.25, preferredTimescale: 600),
            queue: .main
        ) { [weak self] time in
            Task { @MainActor [weak self] in
                guard let self, !self.isScrubbing else { return }
                let sec = time.seconds
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                }
                if self.player?.currentItem?.status == .failed {
                    self.isPlaying = false
                    self.playbackFailed = true
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isPlaying = false
                self.currentTime = 0
                self.player?.seek(to: .zero)
            }
        }

        Task {
            do {
                let playable = try await asset.load(.isPlayable)
                if !playable {
                    playbackFailed = true
                    return
                }
                let cmDuration = try await asset.load(.duration)
                if cmDuration.isNumeric && cmDuration.seconds.isFinite && cmDuration.seconds > 0 {
                    duration = cmDuration.seconds
                }
            } catch {
                playbackFailed = true
            }
        }
    }

    func togglePlayPause() {
        guard let player, !playbackFailed else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
            try? AVAudioSession.sharedInstance().setActive(true)
            if duration > 0 && currentTime >= duration - 0.1 {
                player.seek(to: .zero)
                currentTime = 0
            }
            player.play()
            isPlaying = true
        }
    }

    func seek(to seconds: Double) {
        currentTime = seconds
        let target = CMTime(seconds: max(0, seconds), preferredTimescale: 600)
        player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    func stop() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
        }
        timeObserver = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        endObserver = nil
        player?.pause()
        player = nil
        loadedURL = nil
        isPlaying = false
    }
}

/// Inline audio player card rendered directly inside `ClipboardHistoryDetailSheet`.
struct InlineAudioPlayerCard: View {
    let url: URL
    let filename: String
    let mime: String?
    let subtitle: String
    let onPreviewQuickLook: () -> Void

    @State private var controller = InlineAudioPlayerController()

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                FileTypeBadgeView(mime: mime, filename: filename, size: .medium)

                VStack(alignment: .leading, spacing: 4) {
                    Text(filename)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Button(action: onPreviewQuickLook) {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 34, height: 34)
                        .background(Color(.tertiarySystemFill), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Preview")
            }

            if controller.playbackFailed {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("This audio format can't be played inline. Tap Open in… to play in another app.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(10)
                .background(Color.orange.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                VStack(spacing: 8) {
                    HStack(spacing: 12) {
                        Button {
                            controller.togglePlayPause()
                        } label: {
                            Image(systemName: controller.isPlaying ? "pause.fill" : "play.fill")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.white)
                                .frame(width: 44, height: 44)
                                .background(Color.pink.gradient, in: Circle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(controller.isPlaying ? "Pause" : "Play")

                        VStack(spacing: 4) {
                            Slider(
                                value: Binding(
                                    get: { controller.currentTime },
                                    set: { controller.seek(to: $0) }
                                ),
                                in: 0...max(controller.duration, 1),
                                onEditingChanged: { editing in
                                    controller.isScrubbing = editing
                                }
                            )
                            .tint(.pink)

                            HStack {
                                Text(MediaEncoding.formatDuration(controller.currentTime))
                                Spacer()
                                Text(controller.duration > 0 ? MediaEncoding.formatDuration(controller.duration) : "--:--")
                            }
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(14)
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous)
        )
        .onAppear {
            controller.load(url: url)
        }
        .onChange(of: url) { _, newURL in
            controller.load(url: newURL)
        }
        .onDisappear {
            controller.stop()
        }
    }
}

/// Inline video player card with "Save to Photos" action, rendered inside `ClipboardHistoryDetailSheet`.
struct InlineVideoPlayerCard: View {
    let url: URL
    let filename: String
    let subtitle: String
    let onSavedToast: (String) -> Void

    @State private var player: AVPlayer?
    @State private var savingToPhotos = false
    @State private var photosBanner: String?
    @State private var photosBannerIsError = false

    var body: some View {
        VStack(spacing: 12) {
            if let player {
                VideoPlayer(player: player)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(filename)
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                Button {
                    saveVideoToPhotos()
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
        .background(
            Color(.secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous)
        )
        .onAppear { syncPlayer() }
        .onChange(of: url) { _, _ in syncPlayer() }
        .onDisappear { player?.pause() }
    }

    private func syncPlayer() {
        if (player?.currentItem?.asset as? AVURLAsset)?.url != url {
            player = AVPlayer(url: url)
        }
    }

    private func saveVideoToPhotos() {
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
                onSavedToast(AppLanguage.text("Saved to Photos"))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch {
                photosBannerIsError = true
                photosBanner = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }
}
