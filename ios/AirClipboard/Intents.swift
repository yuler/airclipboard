import AppIntents
import UIKit

/// Push the clipboard (or Shortcut-provided text) without opening the app.
struct PushTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Push Clipboard"
    static let description = IntentDescription("Encrypts the clipboard, or the given text, and sends it to your computers.")

    @Parameter(title: "Text", description: "Leave empty to push the current clipboard.")
    var text: String?

    func perform() async throws -> some IntentResult & ProvidesDialog {
        do {
            let message = if let text { try await AirClipboardService.push(text) } else { try await AirClipboardService.pushClipboard() }
            return .result(dialog: "\(message)")
        } catch {
            throw FeedbackError(error)
        }
    }
}

/// Pull the newest clipboard from your computers or the Relay and write it to the clipboard.
struct PullTextIntent: AppIntent {
    static let title: LocalizedStringResource = "Pull Clipboard"
    static let description = IntentDescription("Copies the newest clipboard from your computers and returns it as text.")

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        do {
            let (message, text) = try await AirClipboardService.pull()
            return .result(value: text ?? "", dialog: "\(message)")
        } catch {
            throw FeedbackError(error)
        }
    }
}

struct AirClipboardShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: PushTextIntent(),
            phrases: ["Push clipboard with \(.applicationName)", "\(.applicationName) push"],
            shortTitle: "Push Clipboard",
            systemImageName: "arrow.up.doc.on.clipboard"
        )
        AppShortcut(
            intent: PullTextIntent(),
            phrases: ["Pull clipboard with \(.applicationName)", "\(.applicationName) pull"],
            shortTitle: "Pull Clipboard",
            systemImageName: "arrow.down.doc"
        )
    }
}
