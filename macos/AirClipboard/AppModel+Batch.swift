import AppKit
import Foundation

extension AppModel {
    func broadcastDroppedFiles(_ urls: [URL]) async {
        let paths = urls.filter(\.isFileURL).map(\.path)
        guard !paths.isEmpty else { return }
        let c = client
        let res: Result<BatchPushResponse, Error> = await Task.detached {
            Result { try c.pushBatch(paths: paths) }
        }.value
        await refresh()
        switch res {
        case .success(let batch):
            let skippedCount = batch.skipped?.count ?? 0
            let detail = skippedCount > 0
                ? String(localized: "Sent \(batch.sent.count) items · \(skippedCount) skipped")
                : String(localized: "Sent \(batch.sent.count) items")
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: true,
                title: String(localized: "Batch Broadcast"),
                detail: detail
            ))
        case .failure(let err):
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Batch Broadcast Failed"),
                detail: Self.broadcastErrorMessage(err)
            ))
        }
    }

    func saveBatchToDownloads(batchID: String) async {
        let c = client
        let res: Result<BatchSaveResponse, Error> = await Task.detached {
            Result { try c.saveBatch(batchId: batchID, dir: nil) }
        }.value
        await refresh()
        switch res {
        case .success(let saved):
            let failedCount = saved.failed?.count ?? 0
            let detail = failedCount > 0
                ? String(localized: "Saved \(saved.savedPaths.count) items · \(failedCount) failed")
                : (saved.savedDir as NSString).lastPathComponent
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: true,
                title: String(localized: "Saved Batch to Downloads"),
                detail: detail
            ))
        case .failure(let err):
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Save Batch Failed"),
                detail: err.localizedDescription
            ))
        }
    }

    func saveBatchWithPanel(batchID: String) async {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = String(localized: "Save Here")
        if let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            panel.directoryURL = downloads
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        let c = client
        let res: Result<BatchSaveResponse, Error> = await Task.detached {
            Result { try c.saveBatch(batchId: batchID, dir: dest.path) }
        }.value
        await refresh()
        switch res {
        case .success(let saved):
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: true,
                title: String(localized: "Saved \(saved.savedPaths.count) Items"),
                detail: dest.lastPathComponent
            ))
        case .failure(let err):
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Save Batch Failed"),
                detail: err.localizedDescription
            ))
        }
    }

    func copyBatchToPasteboard(_ items: [HistoryItem], store: ClipboardHistoryStore) {
        let urls = items.compactMap { item -> NSURL? in
            guard let path = item.imagePath, !path.isEmpty,
                  FileManager.default.fileExists(atPath: path) else { return nil }
            return NSURL(fileURLWithPath: path)
        }
        guard !urls.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls)
        pb.setData(Data(), forType: ClipboardHistoryStore.internalPasteboardType)
        onBroadcastFeedback?(BroadcastFeedback(
            succeeded: true,
            title: String(localized: "Copied \(urls.count) Files"),
            detail: String(localized: "Ready to paste (⌘V)")
        ))
    }
}
