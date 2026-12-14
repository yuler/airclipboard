import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Pushes the first shared plain-text or URL item immediately: no compose UI, never touches UIPasteboard.
final class ShareViewController: UIViewController {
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
            guard let text = await Self.firstText(items) else {
                state.phase = .failed(String(localized: "Only text and links can be pushed."))
                return
            }
            state.phase = .done(try await AirClipboardService.push(text, source: .shared))
            try? await Task.sleep(for: .milliseconds(900))
            finish()
        } catch {
            state.phase = .failed(Feedback.message(for: error))
        }
    }

    private func finish() {
        extensionContext?.completeRequest(returningItems: nil)
    }

    /// Extracts the first web URL or plain-text payload from shared items, falling back across
    /// `loadTransferable`, `loadItem(forTypeIdentifier:)`, and `attributedContentText`.
    static func firstText(_ items: [NSExtensionItem]) async -> String? {
        let providers = items.flatMap { $0.attachments ?? [] }
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               !p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                if let url = await load(URL.self, from: p), !url.isFileURL {
                    return url.absoluteString
                }
                if let extracted = await loadURLString(from: p) {
                    return extracted
                }
            }
            for typeID in [UTType.plainText.identifier, UTType.utf8PlainText.identifier, UTType.text.identifier] {
                guard p.hasItemConformingToTypeIdentifier(typeID) else { continue }
                if let text = await load(String.self, from: p), !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return text
                }
                if let extracted = await loadTextString(typeIdentifier: typeID, from: p),
                   !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return extracted
                }
            }
        }
        for item in items {
            if let text = item.attributedContentText?.string,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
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
