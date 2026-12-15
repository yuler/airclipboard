import AirClipboardKit
import Observation
import UIKit
import UserNotifications

@MainActor @Observable
final class AppModel {
    private(set) var registry: PairingRegistry = PairingRegistry()
    /// A parsed Pairing URI waiting on the confirmation screen.
    var pendingURI: PairingURI?
    var alert: String?
    private(set) var probes: [ProbeResult] = []
    private(set) var probing = false
    private(set) var lastResult: String?
    private(set) var busy = false
    private(set) var history: [ClipboardHistoryItem] = []
    private(set) var autoCaptureClipboard: Bool = true

    private let store = AirClipboardService.store
    private let cache = AirClipboardService.cache
    private let historyStore = AirClipboardService.history

    var pairing: Pairing? { registry.active }
    var pairings: [Pairing] { registry.items }

    var hasReachableRoute: Bool {
        probes.contains { $0.millis != nil }
    }

    init() {
        do { registry = try store.loadRegistry() } catch { alert = Feedback.message(for: error) }
        history = historyStore.load(groupID: registry.active?.id)
        autoCaptureClipboard = historyStore.autoCaptureClipboard
    }

    // MARK: Pairing & Multi-Device Management

    func handle(url: URL) {
        submitPairing(url.absoluteString)
    }

    /// Parses a scanned, pasted, or opened Pairing URI and moves to the confirmation screen.
    func submitPairing(_ raw: String) {
        do { pendingURI = try PairingURI(raw) } catch { alert = Feedback.message(for: error) }
    }

    func confirmPairing(deviceName: String, hostName: String) {
        guard let uri = pendingURI else { return }
        let trimmedPhone = deviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedHost = hostName.trimmingCharacters(in: .whitespacesAndNewlines)
        let new = Pairing(
            uri: uri,
            deviceName: trimmedPhone.isEmpty ? DeviceModel.name : trimmedPhone,
            name: trimmedHost.isEmpty ? uri.hostName : trimmedHost
        )
        do {
            var next = registry
            next.upsert(new)
            try store.saveRegistry(next)
            cache.clear()
            registry = next
            pendingURI = nil
            lastResult = nil
            probes = []
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            Task { await onForeground() }
        } catch {
            alert = Feedback.message(for: error)
        }
    }

    func switchTo(id: String) {
        guard id != registry.activeID else { return }
        var next = registry
        next.select(id: id)
        do {
            try store.saveRegistry(next)
            cache.clear()
            registry = next
            lastResult = nil
            probes = []
            Task { await onForeground() }
        } catch {
            alert = Feedback.message(for: error)
        }
    }

    func renamePairedDevice(id: String, to newName: String) {
        var next = registry
        next.rename(id: id, to: newName)
        do {
            try store.saveRegistry(next)
            registry = next
        } catch {
            alert = Feedback.message(for: error)
        }
    }

    func removePairedDevice(id: String) {
        let wasActive = (id == registry.activeID)
        var next = registry
        next.remove(id: id)
        do {
            try store.saveRegistry(next)
            registry = next
            if wasActive {
                cache.clear()
                probes = []
                lastResult = nil
                if registry.active != nil {
                    Task { await onForeground() }
                }
            }
        } catch {
            alert = Feedback.message(for: error)
        }
    }

    /// Renames this iPhone on the active pairing (and keeps the same name for future pairings).
    func rename(_ name: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var active = registry.active, !trimmed.isEmpty, trimmed != active.deviceName else { return }
        active.deviceName = trimmed
        var next = registry
        next.upsert(active)
        do {
            try store.saveRegistry(next)
            registry = next
        } catch {
            alert = Feedback.message(for: error)
        }
    }

    /// Leave active channel (or remove it from the multi-device list).
    func leave() {
        guard let active = registry.active else { return }
        removePairedDevice(id: active.id)
    }

    // MARK: Sync & History

    /// Refreshes group history from LAN/Relay, probes routes, and announces presence.
    func onForeground() async {
        reloadHistory()
        guard pairing != nil else { return }
        let found = await BonjourBrowser.browse()
        if !found.isEmpty { cache.save(found) }
        async let syncTask: Void = syncHistory()
        async let probeTask: Void = probe()
        _ = await (syncTask, probeTask)
    }

    func reloadHistory() {
        history = historyStore.load(groupID: pairing?.id)
        autoCaptureClipboard = historyStore.autoCaptureClipboard
    }

    func syncHistory() async {
        guard pairing != nil else { return }
        if let merged = try? await AirClipboardService.syncHistory() {
            history = merged
        }
    }

    func probe() async {
        guard !probing, let client = try? AirClipboardService.client() else { return }
        probing = true
        async let probeTask = client.probe()
        async let helloTask = client.hello()
        probes = await probeTask
        _ = await helloTask
        probing = false
    }

    func reportEmptyClipboard() {
        lastResult = String(localized: "Clipboard is empty.")
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    func push(_ text: String) async {
        await run {
            let msg = try await AirClipboardService.push(text)
            history = historyStore.load(groupID: pairing?.id)
            return msg
        }
    }

    func pull() async {
        await run {
            let msg = try await AirClipboardService.pull().message
            history = historyStore.load(groupID: pairing?.id)
            return msg
        }
    }

    func pushHistoryItem(_ item: ClipboardHistoryItem) async {
        await run {
            let msg = try await AirClipboardService.push(item.text)
            history = historyStore.load(groupID: pairing?.id)
            return msg
        }
    }

    func copyHistoryItem(_ item: ClipboardHistoryItem) {
        UIPasteboard.general.string = item.text
        lastResult = String(localized: "Copied to iPhone")
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func deleteHistoryItem(id: UUID) {
        guard let target = history.first(where: { $0.id == id }) else { return }
        history = historyStore.remove(id: id, groupID: pairing?.id)
        Task {
            _ = try? await AirClipboardService.deleteHistoryItem(target)
        }
    }

    func clearHistory() {
        historyStore.clear(groupID: pairing?.id)
        history = []
        Task {
            try? await AirClipboardService.clearHistory()
        }
    }

    func setAutoCaptureClipboard(_ enabled: Bool) {
        historyStore.autoCaptureClipboard = enabled
        autoCaptureClipboard = enabled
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
