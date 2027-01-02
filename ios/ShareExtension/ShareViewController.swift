import AirClipboardKit
import ImageIO
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Pushes the first shared text, link, image, or file immediately: no compose UI, never touches UIPasteboard.
final class ShareViewController: UIViewController {
    enum SharedPayload: Sendable {
        case text(String)
        case image(data: Data, mime: String, filename: String, width: Int?, height: Int?)
        case file(data: Data, mime: String, filename: String)
    }

    private enum MediaLoadResult: Sendable {
        case image(data: Data, mime: String, filename: String, width: Int?, height: Int?)
        case file(data: Data, mime: String, filename: String)
        case tooLarge(bytes: Int)
        case unsupported
    }

    private let state = ShareState()

    override func viewDidLoad() {
        super.viewDidLoad()
        let host = UIHostingController(rootView: ShareStatusView(state: state) { [weak self] in self?.finish() })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.view.backgroundColor = .clear
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        Task { await run(items) }
    }

    private func run(_ items: [NSExtensionItem]) async {
        do {
            let extracted = await Self.extractPayloads(items, limit: ClipClient.maxBatchItems)
            let payloads = extracted.payloads
            guard !payloads.isEmpty else {
                if let firstErr = extracted.firstError {
                    throw firstErr
                }
                state.phase = .failed(String(localized: "Only text, links, images, and files can be pushed."))
                return
            }

            let isBatch = payloads.count > 1
            let batchID = isBatch ? UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16).lowercased() : nil
            let total = payloads.count
            var sentCount = 0
            var lastMessage = ""
            var skippedCount = extracted.skippedCount

            for (idx, payload) in payloads.enumerated() {
                if isBatch {
                    state.progressText = String(localized: "Pushing \(idx + 1) / \(total)…")
                }
                do {
                    switch payload {
                    case .text(let text):
                        lastMessage = try await AirClipboardService.push(text, source: .shared)
                    case .image(let data, let mime, let filename, let width, let height):
                        lastMessage = try await AirClipboardService.pushImage(
                            data,
                            mime: mime,
                            filename: filename,
                            width: width,
                            height: height,
                            batchID: batchID,
                            batchIndex: isBatch ? idx : nil,
                            batchTotal: isBatch ? total : nil,
                            source: .shared
                        )
                    case .file(let data, let mime, let filename):
                        lastMessage = try await AirClipboardService.pushFile(
                            data,
                            mime: mime,
                            filename: filename,
                            batchID: batchID,
                            batchIndex: isBatch ? idx : nil,
                            batchTotal: isBatch ? total : nil,
                            source: .shared
                        )
                    }
                    sentCount += 1
                } catch {
                    if !isBatch { throw error }
                    skippedCount += 1
                }
            }

            let finalMessage: String
            if isBatch {
                if skippedCount > 0 {
                    finalMessage = String(localized: "Sent \(sentCount) items · \(skippedCount) skipped")
                } else {
                    finalMessage = String(localized: "Sent \(sentCount) items")
                }
            } else {
                finalMessage = lastMessage
            }
            state.phase = .done(finalMessage)
            try? await Task.sleep(for: .milliseconds(900))
            finish()
        } catch {
            state.phase = .failed(Feedback.message(for: error))
        }
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    struct ExtractedBatch: Sendable {
        var payloads: [SharedPayload]
        var skippedCount: Int
        var firstError: Error?
    }

    /// Extracts up to `limit` shared payloads (images, files, web URLs, or text) from the Share Sheet.
    static func extractPayloads(_ items: [NSExtensionItem], limit: Int = ClipClient.maxBatchItems) async -> ExtractedBatch {
        let providers = items.flatMap { $0.attachments ?? [] }
        var payloads: [SharedPayload] = []
        var skipped = 0
        var firstError: Error?

        for p in providers {
            if payloads.count >= limit {
                skipped += 1
                continue
            }
            if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               !p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                if let url = await load(URL.self, from: p), !url.isFileURL {
                    payloads.append(.text(url.absoluteString))
                    continue
                }
                if let extracted = await loadURLString(from: p) {
                    payloads.append(.text(extracted))
                    continue
                }
            }
            if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                switch await loadImage(from: p) {
                case .image(let data, let mime, let filename, let width, let height):
                    payloads.append(.image(data: data, mime: mime, filename: filename, width: width, height: height))
                    continue
                case .file(let data, let mime, let filename):
                    payloads.append(.file(data: data, mime: mime, filename: filename))
                    continue
                case .tooLarge(let bytes):
                    skipped += 1
                    firstError = firstError ?? ClipError.tooLarge(bytes: bytes)
                    continue
                case .unsupported:
                    break
                }
            }
            if !p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                var matchedText = false
                for typeID in [UTType.plainText.identifier, UTType.utf8PlainText.identifier, UTType.text.identifier] {
                    guard p.hasItemConformingToTypeIdentifier(typeID) else { continue }
                    if let text = await load(String.self, from: p), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        payloads.append(.text(text))
                        matchedText = true
                        break
                    }
                    if let extracted = await loadTextString(typeIdentifier: typeID, from: p),
                       !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        payloads.append(.text(extracted))
                        matchedText = true
                        break
                    }
                }
                if matchedText { continue }
            }
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                switch await loadFile(from: p) {
                case .image(let data, let mime, let filename, let width, let height):
                    payloads.append(.image(data: data, mime: mime, filename: filename, width: width, height: height))
                    continue
                case .file(let data, let mime, let filename):
                    payloads.append(.file(data: data, mime: mime, filename: filename))
                    continue
                case .tooLarge(let bytes):
                    skipped += 1
                    firstError = firstError ?? ClipError.tooLarge(bytes: bytes)
                    continue
                case .unsupported:
                    skipped += 1
                }
            }
        }
        if payloads.isEmpty {
            for item in items {
                if let text = item.attributedContentText?.string,
                   !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    payloads.append(.text(text))
                    break
                }
            }
        }
        return ExtractedBatch(payloads: payloads, skippedCount: skipped, firstError: firstError)
    }

    private static func load<T: Transferable & Sendable>(_ type: T.Type, from provider: NSItemProvider) async -> T? {
        await withCheckedContinuation { cont in
            _ = provider.loadTransferable(type: type) { cont.resume(returning: try? $0.get()) }
        }
    }

    private static func loadURLString(from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { item, _ in
                let result: String? = item.flatMap { Self.extractURLString(from: $0) }
                cont.resume(returning: result)
            }
        }
    }

    private static func loadTextString(typeIdentifier: String, from provider: NSItemProvider) async -> String? {
        await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: typeIdentifier, options: nil) { item, _ in
                let result: String? = item.flatMap { Self.extractText(from: $0) }
                cont.resume(returning: result)
            }
        }
    }

    private static func loadImage(from provider: NSItemProvider) async -> MediaLoadResult {
        let suggestedName = provider.suggestedName
        let fromItem: MediaLoadResult = await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { item, _ in
                let result = item.map { Self.extractImage(from: $0, suggestedName: suggestedName) } ?? .unsupported
                cont.resume(returning: result)
            }
        }
        if case .unsupported = fromItem {
            return await withCheckedContinuation { cont in
                _ = provider.loadDataRepresentation(forTypeIdentifier: UTType.image.identifier) { data, _ in
                    let result = data.map { Self.prepareImageData($0, suggestedName: suggestedName) } ?? .unsupported
                    cont.resume(returning: result)
                }
            }
        }
        return fromItem
    }

    private static func loadFile(from provider: NSItemProvider) async -> MediaLoadResult {
        let suggestedName = provider.suggestedName
        return await withCheckedContinuation { cont in
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let result = item.map { Self.extractFile(from: $0, suggestedName: suggestedName) } ?? .unsupported
                cont.resume(returning: result)
            }
        }
    }

    nonisolated private static func extractURLString(from item: NSSecureCoding) -> String? {
        if let url = item as? URL, !url.isFileURL {
            return url.absoluteString
        }
        if let str = item as? String, let url = URL(string: str.trimmingCharacters(in: .whitespacesAndNewlines)), !url.isFileURL {
            return url.absoluteString
        }
        if let data = item as? Data,
           let str = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines),
           let url = URL(string: str), !url.isFileURL {
            return url.absoluteString
        }
        return nil
    }

    nonisolated private static func extractText(from item: NSSecureCoding) -> String? {
        if let str = item as? String { return str }
        if let attr = item as? NSAttributedString { return attr.string }
        if let url = item as? URL, !url.isFileURL { return url.absoluteString }
        if let data = item as? Data { return String(data: data, encoding: .utf8) }
        return nil
    }

    // Stay well below the ~120 MiB iOS Share Extension Jetsam ceiling.
    private static let maxShareImageInputBytes = 48 * 1024 * 1024
    private static let maxShareImagePixelEdge = 2400

    nonisolated private static func extractImage(from item: NSSecureCoding, suggestedName: String?) -> MediaLoadResult {
        if let image = item as? UIImage {
            return Self.prepareUIImage(image, suggestedName: suggestedName)
        }
        if let url = item as? URL, url.isFileURL {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            if let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize), fileSize > maxShareImageInputBytes {
                return .tooLarge(bytes: fileSize)
            }
            if let downsampled = Self.downsampleImage(at: url, maxPixelSize: maxShareImagePixelEdge) {
                return Self.prepareUIImage(downsampled, suggestedName: url.lastPathComponent)
            }
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { return .unsupported }
            return Self.prepareImageData(data, suggestedName: url.lastPathComponent)
        }
        if let data = item as? Data, !data.isEmpty {
            if data.count > maxShareImageInputBytes {
                return .tooLarge(bytes: data.count)
            }
            return Self.prepareImageData(data, suggestedName: suggestedName)
        }
        return .unsupported
    }

    nonisolated private static func extractFile(from item: NSSecureCoding, suggestedName: String?) -> MediaLoadResult {
        let fileURL: URL?
        if let url = item as? URL, url.isFileURL {
            fileURL = url
        } else if let data = item as? Data,
                  let url = URL(dataRepresentation: data, relativeTo: nil),
                  url.isFileURL {
            fileURL = url
        } else {
            fileURL = nil
        }
        guard let url = fileURL else { return .unsupported }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let filename = url.lastPathComponent.isEmpty ? (suggestedName ?? "file.bin") : url.lastPathComponent
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        let isImage = mime.hasPrefix("image/")

        // Check file size BEFORE reading bytes into RAM so large videos/archives
        // never trigger an iOS Share Extension Jetsam OOM crash.
        if let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) {
            guard fileSize > 0 else { return .unsupported }
            let limit = isImage ? maxShareImageInputBytes : ClipClient.maxMediaBytes
            if fileSize > limit {
                return .tooLarge(bytes: fileSize)
            }
        }

        if isImage, let downsampled = Self.downsampleImage(at: url, maxPixelSize: maxShareImagePixelEdge) {
            return Self.prepareUIImage(downsampled, suggestedName: filename)
        }

        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return .unsupported }
        if isImage {
            let prepared = Self.prepareImageData(data, suggestedName: filename)
            if case .unsupported = prepared {
                // Fall through to sending as a regular file if UIImage can't decode (e.g., SVG).
            } else {
                return prepared
            }
        }
        guard data.count <= ClipClient.maxMediaBytes else {
            return .tooLarge(bytes: data.count)
        }
        return .file(data: data, mime: mime, filename: filename)
    }

    nonisolated private static func downsampleImage(at url: URL, maxPixelSize: Int) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        return UIImage(cgImage: cg)
    }

    nonisolated private static func prepareImageData(_ data: Data, suggestedName: String?) -> MediaLoadResult {
        if let source = CGImageSourceCreateWithData(data as CFData, nil) {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxShareImagePixelEdge,
            ]
            if let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
                return Self.prepareUIImage(UIImage(cgImage: cg), suggestedName: suggestedName, fallbackByteCount: data.count)
            }
        }
        guard let image = UIImage(data: data) else { return .unsupported }
        return Self.prepareUIImage(image, suggestedName: suggestedName, fallbackByteCount: data.count)
    }

    nonisolated private static func prepareUIImage(
        _ image: UIImage,
        suggestedName: String?,
        fallbackByteCount: Int = ClipClient.maxMediaBytes + 1
    ) -> MediaLoadResult {
        guard let prepared = AirClipboardService.prepareImage(image) else {
            return .tooLarge(bytes: max(fallbackByteCount, ClipClient.maxMediaBytes + 1))
        }
        let ext = prepared.mime == "image/png" ? "png" : "jpg"
        let filename = Self.imageFilename(suggestedName: suggestedName, ext: ext)
        return .image(
            data: prepared.data,
            mime: prepared.mime,
            filename: filename,
            width: prepared.width,
            height: prepared.height
        )
    }

    nonisolated private static func imageFilename(suggestedName: String?, ext: String) -> String {
        let trimmed = (suggestedName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "Photo.\(ext)" }
        let base = URL(fileURLWithPath: trimmed).deletingPathExtension().lastPathComponent
        let stem = base.isEmpty ? "Photo" : base
        return "\(stem).\(ext)"
    }
}

@MainActor @Observable
final class ShareState {
    enum Phase: Equatable {
        case sending
        case done(String)
        case failed(String)
    }

    var phase: Phase = .sending
    var progressText: String = String(localized: "Pushing…")
}

struct ShareStatusView: View {
    let state: ShareState
    let close: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            switch state.phase {
            case .sending:
                ProgressView()
                    .controlSize(.large)
                Text(state.progressText)
            case .done(let message):
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.green)
                    .symbolEffect(.bounce, value: message)
                Text(message)
            case .failed(let message):
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.red)
                Text(message)
                    .multilineTextAlignment(.center)
                Button("Done", action: close)
                    .buttonStyle(.borderedProminent)
            }
        }
        .font(.headline)
        .padding(28)
        .frame(maxWidth: 300)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.default, value: state.phase)
        .sensoryFeedback(trigger: state.phase) { _, new in
            switch new {
            case .done: .success
            case .failed: .error
            case .sending: nil
            }
        }
    }
}
