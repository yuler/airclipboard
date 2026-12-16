import AirClipboardKit
import Foundation
import UIKit

/// Push and Pull for every entry point (app, AppIntents, Share Extension, Control Center),
/// returning the localized one-line feedback each surface shows.
enum AirClipboardService {
    static let store = PairingStore()
    static let cache = EndpointCache()
    static let history = ClipboardHistoryStore()

    private static func activePairing() throws -> Pairing {
        guard let pairing = try store.load() else { throw ClipError.notPaired }
        return pairing
    }

    static func client() throws -> ClipClient {
        let pairing = try activePairing()
        return try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
    }

    static func liveSubscriber() throws -> LiveSubscriber {
        try client().liveSubscriber()
    }

    /// Broadcasts `text` to the active group and returns e.g. "Broadcast · LAN 14ms".
    static func push(_ text: String, source: ClipboardHistorySource = .pushed) async throws -> String {
        let pairing = try activePairing()
        let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
        let outcome = try await client.push(text)
        history.record(
            text: text,
            source: source,
            deviceName: pairing.deviceName,
            remoteID: outcome.envelopeID,
            groupID: pairing.id
        )
        return Feedback.pushed(outcome)
    }

    /// Broadcasts the current clipboard. Requires "Paste from Other Apps: Allow" when not in the foreground.
    static func pushClipboard() async throws -> String {
        let text = await MainActor.run { UIPasteboard.general.string } ?? ""
        return try await push(text)
    }

    /// Fetches and merges the active group's encrypted history queue from Direct Endpoints and Relay.
    @discardableResult
    static func syncHistory() async throws -> [ClipboardHistoryItem] {
        let pairing = try activePairing()
        let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
        let entries = try await client.fetchHistory()
        return history.mergeRemoteEnvelopes(entries, groupID: pairing.id, localSenderID: pairing.senderID)
    }

    /// Deletes a history item locally and broadcasts a tombstone to the active group + Relay.
    @discardableResult
    static func deleteHistoryItem(_ item: ClipboardHistoryItem) async throws -> [ClipboardHistoryItem] {
        let pairing = try activePairing()
        let remaining = history.remove(id: item.id, groupID: pairing.id)
        if let rid = item.remoteID, !rid.isEmpty {
            let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
            try? await client.deleteHistoryItem(id: rid)
        }
        return remaining
    }

    /// Clears the active group's history locally, purges Relay, and broadcasts a clear watermark.
    static func clearHistory() async throws {
        let pairing = try activePairing()
        history.clear(groupID: pairing.id)
        let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
        try? await client.clearHistory()
    }

    /// Copies the newest item from the active group (used by Shortcuts / Control Center).
    static func pull() async throws -> (message: String, text: String?) {
        let pairing = try activePairing()
        let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
        guard let outcome = try await client.pull() else {
            return (String(localized: "Nothing in group yet"), nil)
        }
        let text = outcome.payload.text
        await MainActor.run { UIPasteboard.general.string = text }
        let sender = outcome.payload.sender.isEmpty ? nil : outcome.payload.sender
        history.record(text: text, source: .pulled, deviceName: sender, groupID: pairing.id)
        return (Feedback.pulled(outcome), text)
    }
}

/// A thrown error whose message AppIntents shows as-is.
struct FeedbackError: Error, CustomLocalizedStringResourceConvertible {
    let message: String
    var localizedStringResource: LocalizedStringResource { "\(message)" }

    init(_ error: Error) {
        message = Feedback.message(for: error)
    }
}

enum Feedback {
    static func pushed(_ o: PushOutcome) -> String {
        guard let hit = o.fastestDirect else { return String(localized: "Pushed · Relay") }
        return switch hit.kind {
        case .lan: String(localized: "Pushed · LAN \(hit.millis)ms")
        case .tailscale: String(localized: "Pushed · Tailscale \(hit.millis)ms")
        }
    }

    static func pulled(_ o: PullOutcome, now: Date = .now) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(o.payload.ts))
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        let age = date > now.addingTimeInterval(-5) ? String(localized: "just now") : formatter.localizedString(for: date, relativeTo: now)
        let sender = o.payload.sender
        return sender.isEmpty ? String(localized: "Pulled · \(age)") : String(localized: "Pulled · from \(sender) · \(age)")
    }

    static func message(for error: Error) -> String {
        guard let e = error as? ClipError else { return error.localizedDescription }
        return switch e {
        case .notPaired: String(localized: "AirClipboard is not paired. Open the app to pair.")
        case .emptyText: String(localized: "No text to push. Images and files are not synced.")
        case .tooLarge: String(localized: "Text is over 64 KB. Only short plain text syncs.")
        case .invalidPairingURI: String(localized: "This is not an AirClipboard Pairing URI.")
        case .invalidMasterSecret: String(localized: "The Pairing URI has an invalid Master Secret.")
        case .unsupportedVersion: String(localized: "This Pairing URI needs a newer AirClipboard.")
        case .decryptFailed: String(localized: "Received data could not be decrypted.")
        case .timeout: String(localized: "No computer or Relay answered in time.")
        case .relayUnauthorized: String(localized: "The Relay rejected the token. Pair again.")
        case .relayStatus(let code): String(localized: "The Relay returned HTTP \(code).")
        case .network(let reason): String(localized: "Network error: \(reason)")
        case .keychain(let status): String(localized: "Keychain error \(Int(status)).")
        }
    }
}
