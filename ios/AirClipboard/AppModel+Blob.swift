import AirClipboardKit
import Foundation
import UIKit

struct BlobDownloadState: Equatable, Sendable {
    var progress: Double = 0
    var isDownloading: Bool = false
    var error: String?
}

struct LargeUploadState: Equatable, Sendable {
    var filename: String
    var progress: Double = 0
}

@MainActor
extension AppModel {
    func blobDownloadState(for itemID: UUID) -> BlobDownloadState {
        blobDownloads[itemID] ?? BlobDownloadState()
    }

    func reconcileMediaIfNeeded(for item: ClipboardHistoryItem) {
        guard item.mediaFileName != nil,
              historyStore.mediaURL(for: item) == nil
        else { return }
        _ = historyStore.reconcileMissingMedia(forItemID: item.id, groupID: pairing?.id)
        reloadHistory()
    }

    func downloadBlob(for item: ClipboardHistoryItem) {
        guard blobDownloadTasks[item.id] == nil else { return }
        blobDownloads[item.id] = BlobDownloadState(progress: 0, isDownloading: true, error: nil)

        let itemID = item.id
        blobDownloadTasks[itemID] = Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.blobDownloadTasks[itemID] = nil
                }
            }
            let weakModel = self
            do {
                let updated = try await AirClipboardService.downloadBlob(for: item) { [weak weakModel] fraction in
                    Task { @MainActor [weak weakModel] in
                        guard let weakModel, weakModel.blobDownloads[itemID]?.isDownloading == true else { return }
                        weakModel.blobDownloads[itemID]?.progress = fraction
                    }
                }
                guard !Task.isCancelled, let self else { return }
                self.reloadHistory()
                _ = updated
                self.blobDownloads[itemID] = nil
                self.showLiveToast(AppLanguage.text("Downloaded"))
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch is CancellationError {
                guard let self else { return }
                self.blobDownloads[itemID] = nil
            } catch {
                guard let self else { return }
                self.blobDownloads[itemID] = BlobDownloadState(
                    progress: 0,
                    isDownloading: false,
                    error: Feedback.message(for: error)
                )
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    func cancelBlobDownload(for itemID: UUID) {
        blobDownloadTasks[itemID]?.cancel()
        blobDownloadTasks[itemID] = nil
        blobDownloads[itemID] = nil
    }

    func pushLargeFile(
        fileURL: URL,
        mime: String,
        filename: String,
        duration: Double? = nil,
        width: Int? = nil,
        height: Int? = nil,
        thumbnailBase64: String? = nil,
        removeTempOnFinish: Bool = false
    ) {
        guard largeUploadTask == nil else { return }
        largeUpload = LargeUploadState(filename: filename, progress: 0)

        largeUploadTask = Task { [weak self] in
            defer {
                if removeTempOnFinish {
                    try? FileManager.default.removeItem(at: fileURL)
                }
                Task { @MainActor [weak self] in
                    self?.largeUploadTask = nil
                    self?.largeUpload = nil
                }
            }
            let weakModel = self
            do {
                let msg = try await AirClipboardService.pushLargeFile(
                    fileURL: fileURL,
                    mime: mime,
                    filename: filename,
                    duration: duration,
                    width: width,
                    height: height,
                    thumbnailBase64: thumbnailBase64,
                    selfOnRelayWS: self?.isRelayWSConnected ?? false
                ) { [weak weakModel] fraction in
                    Task { @MainActor [weak weakModel] in
                        weakModel?.largeUpload?.progress = fraction
                    }
                }
                guard !Task.isCancelled, let self else { return }
                self.reloadHistory()
                self.showLiveToast(msg)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } catch is CancellationError {
                // Cancelled by user.
            } catch {
                guard let self else { return }
                self.alert = Feedback.message(for: error)
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    func cancelLargeUpload() {
        largeUploadTask?.cancel()
        largeUploadTask = nil
        largeUpload = nil
    }
}
