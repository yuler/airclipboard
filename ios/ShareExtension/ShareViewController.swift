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

        let providers = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        Task { await run(providers) }
    }

    private func run(_ providers: [NSItemProvider]) async {
        do {
            guard let text = await Self.firstText(providers) else {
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

    /// The first provider that is a web URL (sent as its absolute string) or plain text. Files and images are rejected.
    static func firstText(_ providers: [NSItemProvider]) async -> String? {
        for p in providers {
            if p.hasItemConformingToTypeIdentifier(UTType.url.identifier),
               !p.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
               let url = await load(URL.self, from: p), !url.isFileURL {
                return url.absoluteString
            }
            if p.hasItemConformingToTypeIdentifier(UTType.plainText.identifier),
               let text = await load(String.self, from: p) {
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
