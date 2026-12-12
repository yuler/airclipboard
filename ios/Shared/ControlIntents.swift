import AppIntents
import Foundation
import UserNotifications

// Compiled into both the host app and the Control Center widget so the system runs
// these in the app process, where UIPasteboard and the local network are available.
// Control Center cannot show a dialog, so failures become a local notification.

struct PushControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Push Clipboard"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        do {
            _ = try await AirClipboardService.pushClipboard()
        } catch {
            await FailureNotice.post(title: String(localized: "Push failed"), error: error)
        }
        return .result()
    }
}

struct PullControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Pull Clipboard"
    static let isDiscoverable = false

    func perform() async throws -> some IntentResult {
        do {
            if try await AirClipboardService.pull().text == nil {
                await FailureNotice.post(title: String(localized: "Nothing to pull"), body: String(localized: "No computer or Relay has a recent clipboard."))
            }
        } catch {
            await FailureNotice.post(title: String(localized: "Pull failed"), error: error)
        }
        return .result()
    }
}

enum FailureNotice {
    static func post(title: String, error: Error) async {
        await post(title: title, body: Feedback.message(for: error))
    }

    static func post(title: String, body: String) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
