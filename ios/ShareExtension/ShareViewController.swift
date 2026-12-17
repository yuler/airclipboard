import AirClipboardKit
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
            guard let payload = try await Self.firstPayload(items) else {
                state.phase = .failed(String(localized: "Only text, links, images, and files can be pushed."))
                return
            }
            let message: String
            switch payload {
            case .text(let text):
                message = try await AirClipboardService.push(text, source: .shared)
            case .image(let data, let mime, let filename, let width, let height):
                message = try await AirClipboardService.pushImage(
                    data,
                    mime: mime,
                    filename: filename,
                    width: width,
                    height: height,
                    source: .shared
                )
            case .file(let data, let mime, let filename):
                message = try await AirClipboardService.pushFile(
                    data,
                    mime: mime,
                    filename: filename,
                    source: .shared
                )
            }
            state.phase = .done(message)
            try? await Task.sleep(for: .milliseconds(900))
            finish()
        } catch {
            state.phase = .failed(Feedback.message(for: error))
        }
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// Extracts the first web URL, image, plain-text, or file payload from shared items.
    static func firstPayload(_ items: [NSExtensionItem]) async throws -> SharedPayload? {
        let providers = items.flatMap { $0.attachments ?? [] }
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               !p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                if let url = await load(URL.self, from: p), !url.isFileURL {
                    return .text(url.absoluteString)
                }
                if let extracted = await loadURLString(from: p) {
                    return .text(extracted)
                }
            }
            if p.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                switch await loadImage(from: p) {
                case .image(let data, let mime, let filename, let width, let height):
                    return .image(data: data, mime: mime, filename: filename, width: width, height: height)
                case .file(let data, let mime, let filename):
                    return .file(data: data, mime: mime, filename: filename)
                case .tooLarge(let bytes):
                    throw ClipError.tooLarge(bytes: bytes)
                case .unsupported:
                    break
                }
            }
            if !p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                for typeID in [UTType.plainText.identifier, UTType.utf8PlainText.identifier, UTType.text.identifier] {
                    guard p.hasItemConformingToTypeIdentifier(typeID) else { continue }
                    if let text = await load(String.self, from: p), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return .text(text)
                    }
                    if let extracted = await loadTextString(typeIdentifier: typeID, from: p),
                       !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return .text(extracted)
                    }
                }
            }
            if p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                switch await loadFile(from: p) {
                case .image(let data, let mime, let filename, let width, let height):
                    return .image(data: data, mime: mime, filename: filename, width: width, height: height)
                case .file(let data, let mime, let filename):
                    return .file(data: data, mime: mime, filename: filename)
                case .tooLarge(let bytes):
                    throw ClipError.tooLarge(bytes: bytes)
                case .unsupported:
                    break
                }
            }
        }
        for item in items {
            if let text = item.attributedContentText?.string,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return .text(text)
            }
        }
        return nil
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

    nonisolated private static func extractImage(from item: NSSecureCoding, suggestedName: String?) -> MediaLoadResult {
        if let image = item as? UIImage {
            return Self.prepareUIImage(image, suggestedName: suggestedName)
        }
        if let url = item as? URL, url.isFileURL {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), !data.isEmpty else { return .unsupported }
            return Self.prepareImageData(data, suggestedName: url.lastPathComponent)
        }
        if let data = item as? Data, !data.isEmpty {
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
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return .unsupported }

        let filename = url.lastPathComponent.isEmpty ? (suggestedName ?? "file.bin") : url.lastPathComponent
        let mime = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        if mime.hasPrefix("image/") {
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

    nonisolated private static func prepareImageData(_ data: Data, suggestedName: String?) -> MediaLoadResult {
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
                Text("Pushing…")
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
