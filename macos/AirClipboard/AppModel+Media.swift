import AppKit
import Foundation

enum DaemonVersionCheck {
    /// Returns true only when both versions parse as numeric semver (ignoring "dev")
    /// and the running daemon version is strictly older than the bundled app version.
    static func isOlder(daemon: String?, than app: String?) -> Bool {
        guard let d = parseSemver(daemon), let a = parseSemver(app) else { return false }
        return d < a
    }

    static func parseSemver(_ raw: String?) -> (Int, Int, Int)? {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        if s.caseInsensitiveCompare("dev") == .orderedSame { return nil }
        if let vRange = s.range(of: "v", options: .caseInsensitive) {
            let afterV = String(s[vRange.upperBound...])
            if let first = afterV.first, first.isNumber {
                s = afterV
            }
        }
        if let dash = s.firstIndex(where: { $0 == "-" || $0 == "+" }) {
            s = String(s[..<dash])
        }
        let parts = s.split(separator: ".")
        guard parts.count == 2 || parts.count == 3,
              let major = Int(parts[0]),
              let minor = Int(parts[1]) else { return nil }
        let patch = parts.count == 3 ? Int(parts[2]) : 0
        guard let patch else { return nil }
        return (major, minor, patch)
    }
}

extension AppModel {
    nonisolated static func pasteboardFileURLs(from pasteboard: NSPasteboard) -> [URL] {
        guard let types = pasteboard.types, types.contains(.fileURL) else { return [] }
        return pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL] ?? []
    }

    nonisolated static func formatBroadcastMessage(_ res: PushResponse, group: String) -> String {
        if res.queued == true {
            return String(localized: "Queued · No devices online")
        }
        if let count = res.deliveredCount, count > 0 {
            return String(localized: "Sent to \(count) online")
        }
        return String(localized: "Broadcast to \(group)")
    }

    nonisolated static func executeClipboardBroadcast(
        client: DaemonClient,
        fileURLs: [URL]
    ) async -> Result<PushResponse, Error> {
        guard !fileURLs.isEmpty else {
            return await Task.detached {
                Result { try client.push() }
            }.value
        }

        if fileURLs.count == 1, let url = fileURLs.first {
            guard let info = FileMetadataHelper.inspectSingleFile(at: url) else {
                return .failure(NSError(
                    domain: "AirClipboard",
                    code: 6,
                    userInfo: [NSLocalizedDescriptionKey: String(localized: "Folders cannot be broadcast directly.")]
                ))
            }
            if info.byteSize > FileMetadataHelper.maxLANFileBytes {
                return .failure(NSError(
                    domain: "AirClipboard",
                    code: 4,
                    userInfo: [NSLocalizedDescriptionKey: String(localized: "Files over 1 GB stay local and cannot be broadcast.")]
                ))
            }
            let videoMeta: FileMetadataHelper.VideoMetadata? = info.isVideo
                ? await FileMetadataHelper.extractVideoMetadata(from: info.url)
                : nil
            return await Task.detached {
                Result {
                    try client.pushFile(
                        path: info.url.path,
                        mime: info.mime,
                        filename: info.filename,
                        duration: videoMeta?.duration,
                        width: videoMeta?.width,
                        height: videoMeta?.height,
                        thumbnailBase64: videoMeta?.thumbnailBase64
                    )
                }
            }.value
        }

        let inspectedPaths = fileURLs.compactMap { FileMetadataHelper.inspectSingleFile(at: $0)?.url.path }
        guard !inspectedPaths.isEmpty else {
            return .failure(NSError(
                domain: "AirClipboard",
                code: 6,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Folders cannot be broadcast directly.")]
            ))
        }
        return await Task.detached {
            Result {
                let batch = try client.pushBatch(paths: inspectedPaths)
                return PushResponse(
                    route: batch.sent.first?.route,
                    deliveredCount: batch.deliveredCount,
                    queued: batch.queued
                )
            }
        }.value
    }

    var isRunningOlderDaemon: Bool {
        let appVersion = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String
        return DaemonVersionCheck.isOlder(daemon: status?.daemonVersion, than: appVersion)
    }

    func writeRecentAndWait(id: String) async -> Bool {
        let c = client
        let ok = await Task.detached { (try? c.writeRecent(id: id)) != nil }.value
        if ok {
            await refresh()
        }
        return ok
    }

    func downloadRecentFile(id: String) async -> Result<String, Error> {
        let c = client
        let res: Result<String, Error> = await Task.detached {
            Result { try c.downloadRecent(id: id) }
        }.value
        if case .success = res {
            await refresh()
        }
        return res
    }

    func broadcastHistoryItem(_ item: HistoryItem, store: ClipboardHistoryStore) async -> Result<String, Error> {
        if attachment != .attached {
            return .failure(NSError(
                domain: "AirClipboard",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Daemon is not running.")]
            ))
        }
        if let st = status, !st.paired {
            return .failure(NSError(
                domain: "AirClipboard",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Not paired to a group.")]
            ))
        }

        let c = client
        let imageData = item.kind == .image ? store.imageData(for: item) : nil
        let imagePath = item.imagePath
        let mime = item.mime ?? "image/png"
        let filename = item.filename ?? ""

        let pushResult: Result<PushResponse, Error> = await Task.detached {
            Result {
                if item.isSynced, let remoteID = item.remoteID {
                    return try c.rebroadcastRecent(id: remoteID)
                }
                switch item.kind {
                case .text:
                    return try c.push(text: item.text)
                case .image:
                    if let path = imagePath, FileManager.default.fileExists(atPath: path) {
                        return try c.pushImage(path: path, mime: mime, filename: filename)
                    } else if let data = imageData {
                        return try c.pushImage(data: data, mime: mime, filename: filename)
                    } else {
                        throw NSError(
                            domain: "AirClipboard",
                            code: 3,
                            userInfo: [NSLocalizedDescriptionKey: String(localized: "Image data is no longer available.")]
                        )
                    }
                case .file:
                    if item.isOversizedForBroadcast {
                        throw NSError(
                            domain: "AirClipboard",
                            code: 4,
                            userInfo: [NSLocalizedDescriptionKey: String(localized: "Files over 1 GB stay local and cannot be broadcast.")]
                        )
                    }
                    guard let path = imagePath, !path.isEmpty, FileManager.default.fileExists(atPath: path) else {
                        throw NSError(
                            domain: "AirClipboard",
                            code: 4,
                            userInfo: [NSLocalizedDescriptionKey: String(localized: "Original file is no longer available.")]
                        )
                    }
                    let resolvedMime = item.mime ?? "application/octet-stream"
                    let resolvedName = filename.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : filename
                    return try c.pushFile(
                        path: path,
                        mime: resolvedMime,
                        filename: resolvedName,
                        duration: item.duration,
                        width: item.width,
                        height: item.height,
                        thumbnailBase64: item.thumbnailBase64
                    )
                }
            }
        }.value

        await refresh()
        switch pushResult {
        case .success(let res):
            let group = status?.activeGroupName ?? String(localized: "Group")
            return .success(Self.formatBroadcastMessage(res, group: group))
        case .failure(let err):
            let detail = Self.broadcastErrorMessage(err)
            return .failure(NSError(
                domain: "AirClipboard",
                code: 5,
                userInfo: [NSLocalizedDescriptionKey: detail]
            ))
        }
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

    func loadFullImage(id: String, savedPath: String?) async -> NSImage? {
        if let cached = history?.remoteImage(for: id) {
            return cached
        }
        guard let data = await loadMediaData(id: id, savedPath: savedPath),
              !data.isEmpty,
              let image = HistoryStorage.orientedNSImage(from: data) else {
            return nil
        }
        history?.storeRemoteImage(image, for: id)
        if history?.thumbnail(for: id) == nil,
           let thumb = MediaFormatters.makeThumbnail(from: data) {
            history?.storeThumbnail(thumb, for: id)
        }
        return image
    }

    func saveImageToDownloads(id: String, filename: String?, mime: String?, savedPath: String?) async {
        let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Downloads", isDirectory: true)
        let preferred = MediaFormatters.suggestedFilename(filename: filename, mime: mime)
        let dest = MediaFormatters.uniqueURL(in: downloads, preferredFilename: preferred)
        do {
            try FileManager.default.createDirectory(at: downloads, withIntermediateDirectories: true)
            if let savedPath, !savedPath.isEmpty, FileManager.default.fileExists(atPath: savedPath) {
                let srcURL = URL(fileURLWithPath: savedPath)
                try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.copyItem(at: srcURL, to: dest)
                    FileQuarantine.apply(to: dest)
                }.value
            } else {
                guard let data = await loadMediaData(id: id, savedPath: savedPath) else {
                    onBroadcastFeedback?(BroadcastFeedback(
                        succeeded: false,
                        title: String(localized: "Save failed"),
                        detail: String(localized: "Image data is no longer available.")
                    ))
                    return
                }
                try data.write(to: dest, options: [.atomic])
                FileQuarantine.apply(to: dest)
            }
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
        let hasLocalSource = savedPath.map { !$0.isEmpty && FileManager.default.fileExists(atPath: $0) } ?? false
        var loadedData: Data?
        if !hasLocalSource {
            loadedData = await loadMediaData(id: id, savedPath: savedPath)
            guard loadedData != nil else {
                onBroadcastFeedback?(BroadcastFeedback(
                    succeeded: false,
                    title: String(localized: "Save failed"),
                    detail: String(localized: "Image data is no longer available.")
                ))
                return
            }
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
            if hasLocalSource, let savedPath {
                let srcURL = URL(fileURLWithPath: savedPath)
                try await Task.detached(priority: .userInitiated) {
                    if FileManager.default.fileExists(atPath: dest.path) {
                        try FileManager.default.removeItem(at: dest)
                    }
                    try FileManager.default.copyItem(at: srcURL, to: dest)
                    FileQuarantine.apply(to: dest)
                }.value
            } else if let data = loadedData {
                try data.write(to: dest, options: [.atomic])
                FileQuarantine.apply(to: dest)
            }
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

    func openImageInPreview(id: String, filename: String?, mime: String?, savedPath: String?) async {
        guard let data = await loadMediaData(id: id, savedPath: savedPath), !data.isEmpty else {
            reportPreviewUnavailable()
            return
        }
        openImageDataInPreview(data, filename: filename, mime: mime)
    }

    func openHistoryItemInPreview(_ item: HistoryItem, store: ClipboardHistoryStore) async {
        if item.isFile {
            guard let path = item.imagePath, !path.isEmpty,
                  FileManager.default.fileExists(atPath: path) else {
                onBroadcastFeedback?(BroadcastFeedback(
                    succeeded: false,
                    title: String(localized: "Open failed"),
                    detail: String(localized: "File is not available locally.")
                ))
                return
            }
            let fileURL = URL(fileURLWithPath: path)
            // Always quarantine remote files and refuse to execute non-allowlisted
            // extensions (.terminal, .command, .app, .inetloc, .workflow, etc.).
            if item.remoteID != nil {
                FileQuarantine.apply(to: fileURL)
                let checkName = item.filename ?? fileURL.lastPathComponent
                if !FileMetadataHelper.isSafeOpenableFileExtension(for: checkName)
                    || !FileMetadataHelper.isSafeOpenableFileExtension(for: fileURL.lastPathComponent) {
                    NSWorkspace.shared.activateFileViewerSelecting([fileURL])
                    return
                }
            }
            NSWorkspace.shared.open(fileURL)
            return
        }
        guard item.isImage else { return }
        var data = store.imageData(for: item)
        if (data == nil || data?.isEmpty == true), let remoteID = item.remoteID {
            data = await loadMediaData(id: remoteID, savedPath: item.imagePath)
        }
        guard let data, !data.isEmpty else {
            reportPreviewUnavailable()
            return
        }
        openImageDataInPreview(data, filename: item.filename, mime: item.mime)
    }

    private func openImageDataInPreview(_ data: Data, filename: String?, mime: String?) {
        do {
            let fileURL = try ImagePreviewOpener.writeTemporaryPreviewFile(
                data: data,
                filename: filename,
                mime: mime
            )
            ImagePreviewOpener.openInPreview(fileURL: fileURL)
        } catch {
            onBroadcastFeedback?(BroadcastFeedback(
                succeeded: false,
                title: String(localized: "Preview failed"),
                detail: error.localizedDescription
            ))
        }
    }

    private func reportPreviewUnavailable() {
        onBroadcastFeedback?(BroadcastFeedback(
            succeeded: false,
            title: String(localized: "Preview failed"),
            detail: String(localized: "Image data is no longer available.")
        ))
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
