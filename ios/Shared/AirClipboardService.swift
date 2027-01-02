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

    /// Broadcasts `text` to the active group and returns e.g. "Pushed · LAN 14ms" or "Queued · No devices online".
    static func push(
        _ text: String,
        source: ClipboardHistorySource = .pushed,
        selfOnRelayWS: Bool = false
    ) async throws -> String {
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
        return Feedback.pushed(outcome, selfOnRelayWS: selfOnRelayWS)
    }

    /// Broadcasts an image to the active group and stores its blob in the App Group media store.
    static func pushImage(
        _ data: Data,
        mime: String = "image/png",
        filename: String? = nil,
        width: Int? = nil,
        height: Int? = nil,
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        source: ClipboardHistorySource = .pushed,
        selfOnRelayWS: Bool = false
    ) async throws -> String {
        let pairing = try activePairing()
        let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
        let outcome = try await client.pushImage(
            data,
            mime: mime,
            filename: filename,
            width: width,
            height: height,
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal
        )
        history.recordMedia(
            kind: .image,
            data: data,
            mime: mime,
            filename: filename,
            width: width,
            height: height,
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal,
            source: source,
            deviceName: pairing.deviceName,
            remoteID: outcome.envelopeID,
            groupID: pairing.id
        )
        return Feedback.pushed(outcome, selfOnRelayWS: selfOnRelayWS)
    }

    /// Broadcasts a file to the active group and stores its blob in the App Group media store.
    static func pushFile(
        _ data: Data,
        mime: String,
        filename: String,
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        source: ClipboardHistorySource = .pushed,
        selfOnRelayWS: Bool = false
    ) async throws -> String {
        let pairing = try activePairing()
        let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
        let outcome = try await client.pushFile(
            data,
            mime: mime,
            filename: filename,
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal
        )
        history.recordMedia(
            kind: .file,
            data: data,
            mime: mime,
            filename: filename,
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal,
            source: source,
            deviceName: pairing.deviceName,
            remoteID: outcome.envelopeID,
            groupID: pairing.id
        )
        return Feedback.pushed(outcome, selfOnRelayWS: selfOnRelayWS)
    }

    /// Streams a large file (4–100 MiB) over LAN Direct HTTP (`ACBL` v1) and broadcasts its metadata envelope.
    static func pushLargeFile(
        fileURL: URL,
        mime: String,
        filename: String,
        duration: Double? = nil,
        width: Int? = nil,
        height: Int? = nil,
        thumbnailBase64: String? = nil,
        batchID: String? = nil,
        batchIndex: Int? = nil,
        batchTotal: Int? = nil,
        source: ClipboardHistorySource = .pushed,
        selfOnRelayWS: Bool = false,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> String {
        let pairing = try activePairing()
        let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
        let result = try await client.pushLargeFile(
            fileURL: fileURL,
            mime: mime,
            filename: filename,
            duration: duration,
            width: width,
            height: height,
            thumbnailBase64: thumbnailBase64,
            batchID: batchID,
            batchIndex: batchIndex,
            batchTotal: batchTotal,
            progress: progress
        )
        let byteSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        if byteSize > 0 {
            history.recordLargeFile(
                fileURL: fileURL,
                mime: mime,
                filename: filename,
                byteSize: byteSize,
                duration: duration,
                width: width,
                height: height,
                thumbnailBase64: thumbnailBase64,
                blobID: result.blobID,
                directURLs: result.directURLs,
                batchID: batchID,
                batchIndex: batchIndex,
                batchTotal: batchTotal,
                source: source,
                deviceName: pairing.deviceName,
                remoteID: result.outcome.envelopeID,
                groupID: pairing.id
            )
        }
        return Feedback.pushed(result.outcome, selfOnRelayWS: selfOnRelayWS)
    }

    /// Downloads and decrypts a `lan_only` blob on demand and attaches it to the local history store.
    @discardableResult
    static func downloadBlob(
        for item: ClipboardHistoryItem,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> [ClipboardHistoryItem] {
        guard let blobID = item.blobID, !blobID.isEmpty else {
            throw ClipError.decryptFailed
        }
        let pairing = try activePairing()
        let client = try ClipClient(pairing: pairing, candidates: cache.candidates(for: pairing))
        let tempURL = try await client.downloadBlob(
            blobID: blobID,
            directURLs: item.directEndpointURLs,
            progress: progress
        )
        defer { try? FileManager.default.removeItem(at: tempURL) }
        return history.attachDownloadedMedia(
            forItemID: item.id,
            fileURL: tempURL,
            filename: item.filename,
            groupID: pairing.id
        )
    }

    /// Broadcasts the current clipboard (text or image). Requires "Paste from Other Apps: Allow" when not in foreground.
    static func pushClipboard() async throws -> String {
        let (text, prepared): (String?, (data: Data, mime: String, width: Int, height: Int)?) = await MainActor.run {
            if let str = UIPasteboard.general.string, !str.isEmpty {
                return (str, nil)
            }
            if let img = UIPasteboard.general.image {
                return (nil, prepareImage(img))
            }
            return (nil, nil)
        }
        if let text, !text.isEmpty {
            return try await push(text)
        }
        if let prepared {
            let ext = prepared.mime == "image/png" ? "png" : "jpg"
            return try await pushImage(
                prepared.data,
                mime: prepared.mime,
                filename: "Clipboard.\(ext)",
                width: prepared.width,
                height: prepared.height
            )
        }
        throw ClipError.emptyText
    }

    static let targetImageBytes = 3 * 1024 * 1024 // 3 MiB auto-compression target

    static func prepareImage(_ image: UIImage) -> (data: Data, mime: String, width: Int, height: Int)? {
        let w = Int((image.size.width * image.scale).rounded())
        let h = Int((image.size.height * image.scale).rounded())
        if let png = image.pngData(), png.count <= targetImageBytes {
            return (png, "image/png", w, h)
        }
        for quality in [0.85, 0.7, 0.5] as [CGFloat] {
            if let jpg = image.jpegData(compressionQuality: quality), jpg.count <= targetImageBytes {
                return (jpg, "image/jpeg", w, h)
            }
        }
        if let jpg = image.jpegData(compressionQuality: 0.35), jpg.count <= ClipClient.maxMediaBytes {
            return (jpg, "image/jpeg", w, h)
        }
        return nil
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
            return (AppLanguage.text("Nothing in group yet"), nil)
        }
        if outcome.payload.op != nil {
            return (AppLanguage.text("Nothing in group yet"), nil)
        }
        if outcome.payload.isLANBlob {
            return (AppLanguage.text("Open AirClipboard to download large file"), outcome.payload.filename)
        }
        let sender = outcome.payload.sender.isEmpty ? nil : outcome.payload.sender
        let kind = outcome.payload.effectiveKind
        if (kind == .image || kind == .file), let raw = outcome.payload.decodedMediaData() {
            if kind == .image, let img = UIImage(data: raw) {
                await MainActor.run { UIPasteboard.general.image = img }
            }
            history.recordMedia(
                kind: kind,
                data: raw,
                mime: outcome.payload.mime ?? (kind == .image ? "image/png" : "application/octet-stream"),
                filename: outcome.payload.filename,
                width: outcome.payload.width,
                height: outcome.payload.height,
                source: .pulled,
                deviceName: sender,
                groupID: pairing.id
            )
            return (Feedback.pulled(outcome), outcome.payload.filename ?? AppLanguage.text("Image"))
        }
        let text = outcome.payload.text
        guard !text.isEmpty else {
            return (AppLanguage.text("Nothing in group yet"), nil)
        }
        await MainActor.run { UIPasteboard.general.string = text }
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

enum AppLanguage: String, CaseIterable {
    case system, chinese, english

    static func text(_ resource: LocalizedStringResource) -> String {
        var localized = resource
        localized.locale = current
        return String(localized: localized)
    }

    static var current: Locale {
        let preference = UserDefaults.standard.string(forKey: "appLanguage") ?? ""
        return (Self(rawValue: preference) ?? .system).locale
    }

    var locale: Locale {
        switch self {
        case .system: .autoupdatingCurrent
        case .chinese: Locale(identifier: "zh-Hans")
        case .english: Locale(identifier: "en")
        }
    }
}

enum Feedback {
    static func pushed(_ o: PushOutcome, selfOnRelayWS: Bool = false) -> String {
        if o.isQueued(selfOnRelayWS: selfOnRelayWS) {
            return AppLanguage.text("Queued · No devices online")
        }
        if let hit = o.fastestDirect {
            return switch hit.kind {
            case .lan: AppLanguage.text("Pushed · LAN \(hit.millis)ms")
            case .tailscale: AppLanguage.text("Pushed · Tailscale \(hit.millis)ms")
            }
        }
        if let count = o.deliveredCount(selfOnRelayWS: selfOnRelayWS), count > 0 {
            return AppLanguage.text("Sent to \(count) online")
        }
        return AppLanguage.text("Pushed · Relay")
    }

    static func pulled(_ o: PullOutcome, now: Date = .now) -> String {
        let date = Date(timeIntervalSince1970: TimeInterval(o.payload.ts))
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = AppLanguage.current
        formatter.unitsStyle = .short
        let age = date > now.addingTimeInterval(-5) ? AppLanguage.text("just now") : formatter.localizedString(for: date, relativeTo: now)
        let sender = o.payload.sender
        return sender.isEmpty ? AppLanguage.text("Pulled · \(age)") : AppLanguage.text("Pulled · from \(sender) · \(age)")
    }

    static func message(for error: Error) -> String {
        guard let e = error as? ClipError else { return error.localizedDescription }
        return switch e {
        case .notPaired: AppLanguage.text("AirClipboard is not paired. Open the app to pair.")
        case .emptyText: AppLanguage.text("Clipboard is empty.")
        case .tooLarge: AppLanguage.text("Content exceeds the broadcast size limit.")
        case .invalidPairingURI: AppLanguage.text("This is not an AirClipboard Pairing URI.")
        case .invalidMasterSecret: AppLanguage.text("The Pairing URI has an invalid Master Secret.")
        case .unsupportedVersion: AppLanguage.text("This Pairing URI needs a newer AirClipboard.")
        case .decryptFailed: AppLanguage.text("Received data could not be decrypted.")
        case .timeout: AppLanguage.text("No computer or Relay answered in time.")
        case .relayUnauthorized: AppLanguage.text("The Relay rejected the token. Pair again.")
        case .relayStatus(let code): AppLanguage.text("The Relay returned HTTP \(code).")
        case .network(let reason): AppLanguage.text("Network error: \(reason)")
        case .keychain(let status): AppLanguage.text("Keychain error \(Int(status)).")
        case .lanRequired: AppLanguage.text("Requires same LAN as sender.")
        }
    }
}
