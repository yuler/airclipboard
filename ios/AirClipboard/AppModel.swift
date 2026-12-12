import AirClipboardKit
import Observation
import UIKit
import UserNotifications

@MainActor @Observable
final class AppModel {
    private(set) var pairing: Pairing?
    /// A parsed Pairing URI waiting on the confirmation screen.
    var pendingURI: PairingURI?
    var alert: String?
    private(set) var probes: [ProbeResult] = []
    private(set) var probing = false
    private(set) var lastResult: String?
    private(set) var busy = false

    private let store = AirClipboardService.store
    private let cache = AirClipboardService.cache

    init() {
        do { pairing = try store.load() } catch { alert = Feedback.message(for: error) }
    }

    // MARK: Pairing

    func handle(url: URL) {
        submitPairing(url.absoluteString)
    }

    /// Parses a scanned, pasted, or opened Pairing URI and moves to the confirmation screen.
    func submitPairing(_ raw: String) {
        do { pendingURI = try PairingURI(raw) } catch { alert = Feedback.message(for: error) }
    }

    func confirmPairing(deviceName: String) {
        guard let uri = pendingURI else { return }
        let name = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = Pairing(uri: uri, deviceName: name.isEmpty ? DeviceModel.name : name)
        do {
            try store.save(new)
            cache.clear()
            pairing = new
            pendingURI = nil
            lastResult = nil
            probes = []
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            Task { await onForeground() }
        } catch {
            alert = Feedback.message(for: error)
        }
    }

    func rename(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var p = pairing, !trimmed.isEmpty, trimmed != p.deviceName else { return }
        p.deviceName = trimmed
        do {
            try store.save(p)
            pairing = p
        } catch {
            alert = Feedback.message(for: error)
        }
    }

    /// Leave: delete the local Master Secret and return to unpaired.
    func leave() {
        do {
            try store.delete()
            cache.clear()
            pairing = nil
            probes = []
            lastResult = nil
        } catch {
            alert = Feedback.message(for: error)
        }
    }

    // MARK: Sync

    /// Refreshes the mDNS candidate cache, then probes every route.
    func onForeground() async {
        guard pairing != nil else { return }
        let found = await BonjourBrowser.browse()
        if !found.isEmpty { cache.save(found) }
        await probe()
    }

    func probe() async {
        guard !probing, let client = try? AirClipboardService.client() else { return }
        probing = true
        probes = await client.probe()
        probing = false
    }

    func push(_ text: String) async {
        await run { try await AirClipboardService.push(text) }
    }

    func pull() async {
        await run { try await AirClipboardService.pull().message }
    }

    private func run(_ op: () async throws -> String) async {
        busy = true
        defer { busy = false }
        do {
            lastResult = try await op()
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            lastResult = Feedback.message(for: error)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
