import AppKit
import Foundation

extension AppModel {
    func writeRecentAndWait(id: String) async -> Bool {
        let c = client
        return await Task.detached { (try? c.writeRecent(id: id)) != nil }.value
    }

    func thumbnail(for id: String) -> NSImage? {
        history?.thumbnail(for: id)
    }

    func prefetchThumbnails(for payloads: [RecentPayload]) {
        for payload in payloads where payload.isImage {
            loadThumbnailIfNeeded(id: payload.id, savedPath: payload.savedPath)
        }
    }

    func loadThumbnailIfNeeded(id: String, savedPath: String?) {
        if history?.thumbnail(for: id) != nil || loadingThumbnails.contains(id) {
            return
        }
        loadingThumbnails.insert(id)
        let c = client
        Task { [weak self] in
            defer { self?.loadingThumbnails.remove(id) }
            let data: Data? = await Task.detached {
                if let savedPath, !savedPath.isEmpty,
                   let fileData = try? Data(contentsOf: URL(fileURLWithPath: savedPath)),
                   !fileData.isEmpty {
                    return fileData
                }
                return try? c.recentMedia(id: id)
            }.value
            guard let self, let data, let thumb = MediaFormatters.makeThumbnail(from: data) else { return }
            self.history?.storeThumbnail(thumb, for: id)
        }
    }

    func loadMediaData(id: String, savedPath: String?) async -> Data? {
        let c = client
        return await Task.detached {
            if let savedPath, !savedPath.isEmpty,
               let fileData = try? Data(contentsOf: URL(fileURLWithPath: savedPath)),
               !fileData.isEmpty {
                return fileData
            }
            return try? c.recentMedia(id: id)
        }.value
    }

    func saveImageToDownloads(id: String, filename: String?, mime: String?, savedPath: String?) async {
        guard let data = await loadMediaData(id: id, savedPath: savedPath) else {
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Save failed"),
                detail: String(localized: "Image data is no longer available.")
            ))
            return
        }
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        let preferred = MediaFormatters.suggestedFilename(filename: filename, mime: mime)
        let dest = MediaFormatters.uniqueURL(in: downloads, preferredFilename: preferred)
        do {
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
            try data.write(to: dest, options: [.atomic])
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: true,
                title: String(localized: "Saved to Downloads"),
                detail: dest.lastPathComponent
            ))
        } catch {
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Save failed"),
                detail: error.localizedDescription
            ))
        }
    }

    func saveImageWithPanel(id: String, filename: String?, mime: String?, savedPath: String?) async {
        guard let data = await loadMediaData(id: id, savedPath: savedPath) else {
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Save failed"),
                detail: String(localized: "Image data is no longer available.")
            ))
            return
        }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = MediaFormatters.suggestedFilename(filename: filename, mime: mime)
        if let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            panel.directoryURL = downloads
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            try data.write(to: dest, options: [.atomic])
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: true,
                title: String(localized: "Image saved"),
                detail: dest.lastPathComponent
            ))
        } catch {
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Save failed"),
                detail: error.localizedDescription
            ))
        }
    }

    // MARK: Local-only history items

    private func localHistoryItemData(_ item: HistoryItem, store: ClipboardHistoryStore) -> Data? {
        if item.isFile, let path = item.imagePath, !path.isEmpty {
            return try? Data(contentsOf: URL(fileURLWithPath: path))
        }
        guard item.isImage else { return nil }
        return store.imageData(for: item)
    }

    private func reportLocalSaveUnavailable() {
        onBroadcastFeedback?(BroadcastFeedback(
            succeeded: false,
            title: String(localized: "Save failed"),
            detail: String(localized: "Image data is no longer available.")
        ))
    }

    func saveLocalHistoryItemToDownloads(_ item: HistoryItem, store: ClipboardHistoryStore) async {
        guard let data = localHistoryItemData(item, store: store), !data.isEmpty else {
            reportLocalSaveUnavailable()
            return
        }
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        let preferred = MediaFormatters.suggestedFilename(filename: item.filename, mime: item.mime)
        let dest = MediaFormatters.uniqueURL(in: downloads, preferredFilename: preferred)
        do {
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
            try data.write(to: dest, options: [.atomic])
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: true,
                title: String(localized: "Saved to Downloads"),
                detail: dest.lastPathComponent
            ))
        } catch {
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Save failed"),
                detail: error.localizedDescription
            ))
        }
    }

    func saveLocalHistoryItemWithPanel(_ item: HistoryItem, store: ClipboardHistoryStore) async {
        guard let data = localHistoryItemData(item, store: store), !data.isEmpty else {
            reportLocalSaveUnavailable()
            return
        }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = MediaFormatters.suggestedFilename(filename: item.filename, mime: item.mime)
        if let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first {
            panel.directoryURL = downloads
        }
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        do {
            try data.write(to: dest, options: [.atomic])
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: true,
                title: String(localized: "Image saved"),
                detail: dest.lastPathComponent
            ))
        } catch {
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Save failed"),
                detail: error.localizedDescription
            ))
        }
    }
}
