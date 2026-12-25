import AirClipboardKit
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct LiveBroadcastCardView: View {
    @Binding var pendingBroadcast: PendingBroadcast?
    @Binding var pendingBatch: PendingBatchBroadcast?
    @Binding var showingAllowPaste: Bool
    @Environment(AppModel.self) private var model

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var showingFileImporter = false
    @State private var preparingMedia = false

    private var isBusy: Bool {
        model.busy || model.largeUpload != nil || model.batchUpload != nil || preparingMedia
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "doc.on.clipboard").foregroundStyle(.tint)
                Text("Clipboard").font(.callout.bold())
                Spacer()
                if model.canAutoReadClipboard {
                    Button { model.refreshClipboardPreview() } label: {
                        Label("Refresh", systemImage: "arrow.clockwise").labelStyle(.iconOnly)
                    }.buttonStyle(.borderless).foregroundStyle(.secondary)
                } else {
                    Text(model.pastePermissionVerified ? "Auto-read off" : "Not Tested")
                        .foregroundStyle(.secondary).font(.subheadline)
                }
            }
            if let batch = model.batchUpload {
                batchUploadProgressView(batch)
            } else if let upload = model.largeUpload {
                largeUploadProgressView(upload)
            } else {
                preview
            }
            HStack(spacing: 6) {
                mediaPickerStrip
                Spacer(minLength: 0)
                if model.canAutoReadClipboard {
                    Button(action: sendPreview) {
                        HStack(spacing: 6) {
                            Image(systemName: "paperplane")
                            Text("Broadcast")
                        }.font(.subheadline.bold()).frame(minHeight: 26)
                    }
                    .airGlassProminentButton()
                    .disabled(model.clipboardSnapshot == nil || model.clipboardSnapshot?.isOversized == true || isBusy)
                } else {
                    PasteButton(payloadType: String.self) { strings in
                        let text = strings.first ?? ""
                        Task { @MainActor in
                            if text.isEmpty { model.reportEmptyClipboard() }
                            else { pendingBroadcast = PendingBroadcast(text: text) }
                        }
                    }
                    .buttonBorderShape(.capsule)
                    .disabled(isBusy)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(17)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 23))
        .onChange(of: selectedPhotoItems) { _, newItems in
            guard !newItems.isEmpty else { return }
            selectedPhotoItems = []
            Task {
                await handlePickedMediaItems(newItems)
            }
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.item],
            allowsMultipleSelection: true
        ) { result in
            handlePickedFiles(result)
        }
    }

    private func batchUploadProgressView(_ batch: BatchUploadState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("Pushing \(batch.currentIndex + 1) / \(batch.total)", systemImage: "arrow.up.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(Int((batch.overallProgress * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: batch.overallProgress)
                .progressViewStyle(.linear)
            HStack {
                Text(batch.currentFilename)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                Button("Cancel", role: .cancel) {
                    model.cancelBatchUpload()
                }
                .font(.caption.weight(.semibold))
            }
        }
    }

    private func largeUploadProgressView(_ upload: LargeUploadState) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label(upload.filename, systemImage: "arrow.up.circle.fill")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Spacer()
                Text("\(Int((upload.progress * 100).rounded()))%")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: upload.progress)
                .progressViewStyle(.linear)
            HStack {
                Text("Uploading over LAN…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Cancel", role: .cancel) {
                    model.cancelLargeUpload()
                }
                .font(.caption.weight(.semibold))
            }
        }
    }

    @ViewBuilder private var preview: some View {
        if !model.pastePermissionVerified || (model.canAutoReadClipboard && model.clipboardSnapshot == nil) {
            HStack {
                Text("Paste from Other Apps").font(.callout)
                Spacer()
                Button("Quick Test") { showingAllowPaste = true }
                    .airGlassButton().controlSize(.small)
            }
        } else if let snapshot = model.clipboardSnapshot {
            if let data = snapshot.imageData, let image = UIImage(data: data) {
                HStack {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 52, height: 52)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    Text(snapshot.imageSummary).font(.subheadline)
                }
            } else {
                Text(snapshot.trimmedText).lineLimit(2)
            }
            if snapshot.isOversized {
                Text(snapshot.isImageOnly ? "File exceeds the 4 MiB broadcast limit." : "Exceeds 64 KiB broadcast limit.")
                    .font(.caption).foregroundStyle(.red)
            }
        }
    }

    private func sendPreview() {
        if let snapshot = model.clipboardSnapshot, let data = snapshot.imageData {
            let mime = snapshot.imageMime ?? "image/png"
            pendingBroadcast = PendingBroadcast(content: .image(
                data: data, mime: mime, filename: mime == "image/png" ? "Clipboard.png" : "Clipboard.jpg",
                width: snapshot.imageWidth, height: snapshot.imageHeight
            ))
        } else {
            guard let text = model.clipboardSnapshot?.trimmedText, !text.isEmpty else { return }
            Task { await model.push(text) }
        }
    }

    private var mediaPickerStrip: some View {
        HStack(spacing: 12) {
            PhotosPicker(
                selection: $selectedPhotoItems,
                maxSelectionCount: ClipClient.maxBatchItems,
                matching: .any(of: [.images, .videos]),
                photoLibrary: .shared()
            ) {
                HStack(spacing: 4) {
                    Image(systemName: "photo.on.rectangle").foregroundStyle(.tint)
                    Text("Media")
                }
            }
            Button { showingFileImporter = true } label: {
                HStack(spacing: 4) {
                    Image(systemName: "doc").foregroundStyle(.tint)
                    Text("File")
                }
            }
        }
        .buttonStyle(.plain)
        .font(.subheadline.weight(.medium))
        .padding(.horizontal, 12)
        .frame(minHeight: 40)
        .airGlassSurface(in: Capsule())
        .disabled(isBusy)
    }

    private func handlePickedMediaItems(_ items: [PhotosPickerItem]) async {
        if items.count == 1, let first = items.first {
            await handlePickedMedia(first)
            return
        }
        preparingMedia = true
        defer { preparingMedia = false }
        var drafts: [BatchDraftItem] = []
        var skipped: [String] = []
        for (idx, item) in items.prefix(ClipClient.maxBatchItems).enumerated() {
            let isMovie = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
            if isMovie, let picked = try? await item.loadTransferable(type: VideoFileTransferable.self) {
                if let draft = await buildFileDraft(picked.url, originalFilename: nil, isAlreadyTemp: true, skipped: &skipped) {
                    drafts.append(draft)
                }
                continue
            }
            guard let rawData = try? await item.loadTransferable(type: Data.self) else { continue }
            if let uiImage = UIImage(data: rawData), let prepared = MediaEncoding.prepareImage(uiImage) {
                let ext = prepared.mime == "image/png" ? "png" : "jpg"
                drafts.append(BatchDraftItem(
                    content: .image(data: prepared.data, mime: prepared.mime, filename: "Photo_\(idx + 1).\(ext)", width: prepared.width, height: prepared.height),
                    isTempFile: false
                ))
            } else if rawData.count <= ClipClient.maxMediaBytes {
                let mime = MediaEncoding.mimeType(forImageData: rawData)
                let ext = mime == "image/png" ? "png" : "jpg"
                drafts.append(BatchDraftItem(
                    content: .image(data: rawData, mime: mime, filename: "Photo_\(idx + 1).\(ext)", width: nil, height: nil),
                    isTempFile: false
                ))
            } else {
                skipped.append("Photo_\(idx + 1) (>4 MiB)")
            }
        }
        if drafts.count == 1, skipped.isEmpty {
            pendingBroadcast = PendingBroadcast(content: drafts[0].content)
        } else if !drafts.isEmpty {
            pendingBatch = PendingBatchBroadcast(items: drafts, skippedReasons: skipped)
        }
    }

    private func handlePickedMedia(_ item: PhotosPickerItem) async {
        preparingMedia = true
        defer { preparingMedia = false }

        let isMovie = item.supportedContentTypes.contains { $0.conforms(to: .movie) }
        if isMovie, let picked = try? await item.loadTransferable(type: VideoFileTransferable.self) {
            await preparePickedFileURL(picked.url, originalFilename: nil, isAlreadyTemp: true)
            return
        }

        guard let rawData = try? await item.loadTransferable(type: Data.self) else { return }
        if let uiImage = UIImage(data: rawData), let prepared = MediaEncoding.prepareImage(uiImage) {
            let ext = prepared.mime == "image/png" ? "png" : "jpg"
            pendingBroadcast = PendingBroadcast(
                content: .image(
                    data: prepared.data,
                    mime: prepared.mime,
                    filename: "Photo.\(ext)",
                    width: prepared.width,
                    height: prepared.height
                )
            )
        } else {
            let mime = MediaEncoding.mimeType(forImageData: rawData)
            let ext = mime == "image/png" ? "png" : "jpg"
            pendingBroadcast = PendingBroadcast(
                content: .image(
                    data: rawData,
                    mime: mime,
                    filename: "Photo.\(ext)",
                    width: nil,
                    height: nil
                )
            )
        }
    }

    private func handlePickedFiles(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, !urls.isEmpty else { return }
        if urls.count == 1 {
            handlePickedFile(result)
            return
        }
        var copiedFiles: [(URL, String)] = []
        var skipped: [String] = []
        for url in urls.prefix(ClipClient.maxBatchItems) {
            let accessed = url.startAccessingSecurityScopedResource()
            let filename = url.lastPathComponent
            let ext = url.pathExtension
            let isDir = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if isDir {
                if accessed { url.stopAccessingSecurityScopedResource() }
                skipped.append("\(filename) (directory)")
                continue
            }
            let tempURL = FileManager.default.temporaryDirectory
                .appending(path: "airclipboard-file-\(UUID().uuidString)\(ext.isEmpty ? "" : ".\(ext)")")
            do {
                try FileManager.default.copyItem(at: url, to: tempURL)
                copiedFiles.append((tempURL, filename))
            } catch {
                skipped.append("\(filename) (unreadable)")
            }
            if accessed { url.stopAccessingSecurityScopedResource() }
        }
        Task {
            preparingMedia = true
            defer { preparingMedia = false }
            var drafts: [BatchDraftItem] = []
            for (tempURL, filename) in copiedFiles {
                if let draft = await buildFileDraft(tempURL, originalFilename: filename, isAlreadyTemp: true, skipped: &skipped) {
                    drafts.append(draft)
                }
            }
            if drafts.count == 1, skipped.isEmpty {
                pendingBroadcast = PendingBroadcast(content: drafts[0].content)
            } else if !drafts.isEmpty {
                pendingBatch = PendingBatchBroadcast(items: drafts, skippedReasons: skipped)
            }
        }
    }

    private func buildFileDraft(_ url: URL, originalFilename: String?, isAlreadyTemp: Bool, skipped: inout [String]) async -> BatchDraftItem? {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        let filename = originalFilename ?? url.lastPathComponent
        guard size > 0 else {
            if isAlreadyTemp { try? FileManager.default.removeItem(at: url) }
            skipped.append("\(filename) (empty)")
            return nil
        }
        if size > ClipClient.maxLANBlobBytes {
            if isAlreadyTemp { try? FileManager.default.removeItem(at: url) }
            skipped.append("\(filename) (>100 MiB)")
            return nil
        }
        let mime = MediaEncoding.mimeType(for: url)
        if size <= ClipClient.maxMediaBytes {
            defer { if isAlreadyTemp { try? FileManager.default.removeItem(at: url) } }
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
            if mime.hasPrefix("image/"), let uiImage = UIImage(data: data), let prepared = MediaEncoding.prepareImage(uiImage) {
                return BatchDraftItem(
                    content: .image(data: prepared.data, mime: prepared.mime, filename: filename, width: prepared.width, height: prepared.height),
                    isTempFile: false
                )
            }
            return BatchDraftItem(content: .file(data: data, mime: mime, filename: filename), isTempFile: false)
        }
        var duration: Double?
        var width: Int?
        var height: Int?
        var thumbData: Data?
        if mime.hasPrefix("video/") {
            let meta = await MediaEncoding.extractVideoMetadata(url: url)
            duration = meta.duration
            width = meta.width
            height = meta.height
            thumbData = meta.thumbnailData
        }
        return BatchDraftItem(
            content: .largeFile(url: url, mime: mime, filename: filename, byteSize: size, duration: duration, width: width, height: height, thumbnailData: thumbData),
            isTempFile: isAlreadyTemp
        )
    }

    private func handlePickedFile(_ result: Result<[URL], Error>) {
        guard case .success(let urls) = result, let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        let filename = url.lastPathComponent
        let ext = url.pathExtension
        let tempURL = FileManager.default.temporaryDirectory
            .appending(path: "airclipboard-file-\(UUID().uuidString)\(ext.isEmpty ? "" : ".\(ext)")")
        let copied: Bool
        do {
            try FileManager.default.copyItem(at: url, to: tempURL)
            copied = true
        } catch {
            copied = false
        }
        if accessed { url.stopAccessingSecurityScopedResource() }
        guard copied else { return }

        Task {
            preparingMedia = true
            defer { preparingMedia = false }
            await preparePickedFileURL(tempURL, originalFilename: filename, isAlreadyTemp: true)
        }
    }

    private func preparePickedFileURL(_ url: URL, originalFilename: String?, isAlreadyTemp: Bool) async {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > 0 else {
            if isAlreadyTemp { try? FileManager.default.removeItem(at: url) }
            return
        }
        let mime = MediaEncoding.mimeType(for: url)
        let ext = url.pathExtension.isEmpty ? "bin" : url.pathExtension
        let filename = originalFilename ?? (mime.hasPrefix("video/") ? "Video.\(ext)" : url.lastPathComponent)

        if size <= ClipClient.maxMediaBytes {
            defer { if isAlreadyTemp { try? FileManager.default.removeItem(at: url) } }
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { return }
            if mime.hasPrefix("image/"), let uiImage = UIImage(data: data), let prepared = MediaEncoding.prepareImage(uiImage) {
                pendingBroadcast = PendingBroadcast(
                    content: .image(
                        data: prepared.data,
                        mime: prepared.mime,
                        filename: filename,
                        width: prepared.width,
                        height: prepared.height
                    )
                )
            } else {
                pendingBroadcast = PendingBroadcast(
                    content: .file(data: data, mime: mime, filename: filename)
                )
            }
            return
        }

        var duration: Double?
        var width: Int?
        var height: Int?
        var thumbData: Data?
        if mime.hasPrefix("video/") {
            let meta = await MediaEncoding.extractVideoMetadata(url: url)
            duration = meta.duration
            width = meta.width
            height = meta.height
            thumbData = meta.thumbnailData
        }

        pendingBroadcast = PendingBroadcast(
            content: .largeFile(
                url: url,
                mime: mime,
                filename: filename,
                byteSize: size,
                duration: duration,
                width: width,
                height: height,
                thumbnailData: thumbData
            )
        )
    }
}
