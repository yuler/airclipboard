import AirClipboardKit
import Foundation
import Photos
import UIKit

struct BatchDraftItem: Identifiable, Sendable {
    let id = UUID()
    let content: PendingBroadcast.Content
    let isTempFile: Bool

    var filename: String {
        switch content {
        case .text: return "Text"
        case .image(_, _, let filename, _, _): return filename
        case .file(_, _, let filename): return filename
        case .largeFile(_, _, let filename, _, _, _, _, _): return filename
        }
    }

    var byteSize: Int {
        switch content {
        case .text(let text): return text.utf8.count
        case .image(let data, _, _, _, _): return data.count
        case .file(let data, _, _): return data.count
        case .largeFile(_, _, _, let byteSize, _, _, _, _): return byteSize
        }
    }

    var isLANOnly: Bool {
        if case .largeFile = content { return true }
        return false
    }

    var previewImage: UIImage? {
        switch content {
        case .image(let data, _, _, _, _): return UIImage(data: data)
        case .largeFile(_, _, _, _, _, _, _, let thumb): return thumb.flatMap(UIImage.init(data:))
        default: return nil
        }
    }

    func cleanupTempFile() {
        guard isTempFile, case .largeFile(let url, _, _, _, _, _, _, _) = content else { return }
        try? FileManager.default.removeItem(at: url)
    }
}

struct PendingBatchBroadcast: Identifiable, Sendable {
    let id = UUID()
    var items: [BatchDraftItem]
    var skippedReasons: [String] = []

    var totalBytes: Int {
        items.reduce(0) { $0 + $1.byteSize }
    }

    var lanOnlyCount: Int {
        items.filter(\.isLANOnly).count
    }

    func cleanupAllTempFiles() {
        for item in items { item.cleanupTempFile() }
    }
}

struct BatchUploadState: Equatable, Sendable {
    var currentIndex: Int
    var total: Int
    var currentFilename: String
    var itemProgress: Double = 0

    var overallProgress: Double {
        guard total > 0 else { return 0 }
        return (Double(currentIndex) + itemProgress) / Double(total)
    }
}

@MainActor
extension AppModel {
    func pushBatch(_ draft: PendingBatchBroadcast) {
        guard batchUploadTask == nil, !draft.items.isEmpty else { return }
        let items = draft.items
        let total = items.count
        let batchID = total > 1
            ? String(UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)).lowercased()
            : nil

        batchUpload = BatchUploadState(currentIndex: 0, total: total, currentFilename: items[0].filename, itemProgress: 0)

        batchUploadTask = Task { [weak self] in
            defer {
                for item in items { item.cleanupTempFile() }
                Task { @MainActor [weak self] in
                    self?.batchUploadTask = nil
                    self?.batchUpload = nil
                }
            }

            var sent = 0
            var failed = 0
            for (idx, item) in items.enumerated() {
                if Task.isCancelled { break }
                self?.batchUpload = BatchUploadState(
                    currentIndex: idx,
                    total: total,
                    currentFilename: item.filename,
                    itemProgress: 0
                )
                let weakModel = self
                do {
                    switch item.content {
                    case .text(let text):
                        _ = try await AirClipboardService.push(text)
                    case .image(let data, let mime, let filename, let w, let h):
                        _ = try await AirClipboardService.pushImage(
                            data,
                            mime: mime,
                            filename: filename,
                            width: w,
                            height: h,
                            batchID: batchID,
                            batchIndex: batchID != nil ? idx : nil,
                            batchTotal: batchID != nil ? total : nil
                        )
                    case .file(let data, let mime, let filename):
                        _ = try await AirClipboardService.pushFile(
                            data,
                            mime: mime,
                            filename: filename,
                            batchID: batchID,
                            batchIndex: batchID != nil ? idx : nil,
                            batchTotal: batchID != nil ? total : nil
                        )
                    case .largeFile(let url, let mime, let filename, _, let duration, let w, let h, let thumbData):
                        _ = try await AirClipboardService.pushLargeFile(
                            fileURL: url,
                            mime: mime,
                            filename: filename,
                            duration: duration,
                            width: w,
                            height: h,
                            thumbnailBase64: thumbData?.base64EncodedString(),
                            batchID: batchID,
                            batchIndex: batchID != nil ? idx : nil,
                            batchTotal: batchID != nil ? total : nil
                        ) { [weak weakModel] fraction in
                            Task { @MainActor [weak weakModel] in
                                weakModel?.batchUpload?.itemProgress = fraction
                            }
                        }
                    }
                    sent += 1
                } catch is CancellationError {
                    break
                } catch {
                    failed += 1
                }
            }

            guard let self else { return }
            self.reloadHistory()
            if sent > 0 {
                let msg = failed > 0
                    ? String(localized: "Sent \(sent) items · \(failed) failed")
                    : String(localized: "Sent \(sent) items")
                self.showLiveToast(msg)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            } else if failed > 0 {
                self.alert = String(localized: "Failed to broadcast batch items.")
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    func cancelBatchUpload() {
        batchUploadTask?.cancel()
        batchUploadTask = nil
        batchUpload = nil
    }

    /// Saves all media items in a batch to the Photos library (auto-downloading any undownloaded LAN blobs).
    func saveBatchMediaToPhotos(_ items: [ClipboardHistoryItem]) async -> (saved: Int, failed: Int) {
        var saved = 0
        var failed = 0
        for item in items {
            var current = item
            if current.needsDownload {
                do {
                    _ = try await AirClipboardService.downloadBlob(for: current)
                    reloadHistory()
                    if let refreshed = history.first(where: { $0.id == current.id }) {
                        current = refreshed
                    }
                } catch {
                    failed += 1
                    continue
                }
            }
            guard let url = historyStore.mediaURL(for: current) else {
                failed += 1
                continue
            }
            do {
                try await PHPhotoLibrary.shared().performChanges {
                    if current.isVideo {
                        PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
                    } else {
                        PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: url)
                    }
                }
                saved += 1
            } catch {
                failed += 1
            }
        }
        let msg = failed > 0
            ? String(localized: "Saved \(saved) to Photos · \(failed) failed")
            : String(localized: "Saved \(saved) to Photos")
        showLiveToast(msg)
        return (saved, failed)
    }
}
