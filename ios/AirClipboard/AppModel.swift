import AirClipboardKit
import Observation
import UIKit
import UserNotifications

struct LiveToast: Equatable, Identifiable, Sendable {
    let id = UUID()
    let message: String
    let isIncoming: Bool
}

@MainActor @Observable
final class AppModel {
    private(set) var registry: PairingRegistry = PairingRegistry()
    /// A parsed Pairing URI waiting on the confirmation screen.
    var pendingURI: PairingURI?
    var alert: String?
    private(set) var probes: [ProbeResult] = []
    private(set) var probing = false
    private(set) var busy = false
    private(set) var history: [ClipboardHistoryItem] = []

    private(set) var autoCaptureClipboard: Bool = false
    private(set) var liveSyncEnabled: Bool = true
    private(set) var autoCopyIncoming: Bool = true
    private(set) var pastePermissionVerified: Bool = false

    private(set) var clipboardSnapshot: ClipboardSnapshot?
    private(set) var liveToast: LiveToast?
    private(set) var highlightedItemID: UUID?
    private(set) var liveRouteState: LiveRouteState = .disconnected
    var blobDownloads: [UUID: BlobDownloadState] = [:]
    var largeUpload: LargeUploadState?
    var batchUpload: BatchUploadState?

    let store = AirClipboardService.store
    let cache = AirClipboardService.cache
    let historyStore = AirClipboardService.history

    @ObservationIgnored private var liveWSTask: Task<Void, Never>?
    @ObservationIgnored private var livePollTask: Task<Void, Never>?
    @ObservationIgnored private var toastClearTask: Task<Void, Never>?
    @ObservationIgnored var blobDownloadTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored var largeUploadTask: Task<Void, Never>?
    @ObservationIgnored var batchUploadTask: Task<Void, Never>?

    private static let catchupAutoCopyWindow: TimeInterval = 5 * 60

    var pairing: Pairing? { registry.active }
    var pairings: [Pairing] { registry.items }

    var hasReachableRoute: Bool {
        probes.contains { $0.millis != nil }
    }

    var isLiveWSConnected: Bool {
        liveRouteState.isConnected
    }

    var isRelayWSConnected: Bool {
        if case .connected(.relay, _) = liveRouteState { return true }
        return false
    }

    var bestRouteSummary: String? {
        let reachable = probes.compactMap { probe -> (String, Int)? in
            guard let ms = probe.millis else { return nil }
            switch probe.target {
            case .direct(_, .lan): return ("LAN", ms)
            case .direct(_, .tailscale): return ("Tailscale", ms)
            case .relay: return ("Relay", ms)
            }
        }
        guard let fastest = reachable.min(by: { $0.1 < $1.1 }) else { return nil }
        return "\(fastest.0) · \(fastest.1) ms"
    }

    var canAutoReadClipboard: Bool {
        pastePermissionVerified && autoCaptureClipboard
    }

    init() {
        do { registry = try store.loadRegistry() } catch { alert = Feedback.message(for: error) }
        reloadPreferencesAndHistory()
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
            probes = []
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            Task { await onForeground() }
            startLiveSync()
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
            probes = []
            highlightedItemID = nil
            Task { await onForeground() }
            startLiveSync()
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
            historyStore.clear(groupID: id)
            registry = next
            if wasActive {
                history = []
                cache.clear()
                probes = []
                highlightedItemID = nil
                if registry.active != nil {
                    Task { await onForeground() }
                    startLiveSync()
                } else {
                    stopLiveSync()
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

    // MARK: Foreground Sync, Live Receive & Clipboard Preview

    /// Refreshes group history from LAN/Relay, probes routes, announces presence, and updates preview.
    func onForeground() async {
        reloadPreferencesAndHistory()
        refreshClipboardPreview()
        guard pairing != nil else { return }
        let found = await BonjourBrowser.browse()
        if !found.isEmpty {
            cache.save(found)
            if liveSyncEnabled {
                if case .connected(.lan, _) = liveRouteState {
                    // Already live on LAN WebSocket.
                } else {
                    startLiveSync()
                }
            }
        }
        async let syncTask: Void = syncHistory(detectIncoming: true)
        async let probeTask: Void = probe()
        _ = await (syncTask, probeTask)
    }

    func startLiveSync() {
        stopLiveSync()
        guard liveSyncEnabled, pairing != nil else { return }
        startFallbackPolling()

        guard let subscriber = try? AirClipboardService.liveSubscriber() else { return }
        liveWSTask = Task { [weak self] in
            for await event in subscriber.events() {
                guard !Task.isCancelled, let self, self.liveSyncEnabled, self.pairing != nil else { break }
                switch event {
                case .state(let state):
                    let wasConnected = self.liveRouteState.isConnected
                    self.liveRouteState = state
                    if state.isConnected {
                        self.stopFallbackPolling()
                        if !wasConnected {
                            Task { await self.syncHistory(detectIncoming: true) }
                        }
                    } else {
                        self.startFallbackPolling()
                    }
                case .envelope(let env, let payload):
                    self.handleLiveEnvelope(env, payload: payload)
                }
            }
            if let self, !Task.isCancelled {
                self.liveRouteState = .disconnected
                if self.liveSyncEnabled, self.pairing != nil {
                    self.startFallbackPolling()
                }
            }
        }
    }

    func stopLiveSync() {
        liveWSTask?.cancel()
        liveWSTask = nil
        stopFallbackPolling()
        liveRouteState = .disconnected
    }

    private func startFallbackPolling() {
        guard livePollTask == nil, liveSyncEnabled, pairing != nil else { return }
        livePollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2.5))
                guard !Task.isCancelled, let self, self.liveSyncEnabled, self.pairing != nil else { break }
                if self.isLiveWSConnected { break }
                await self.syncHistory(detectIncoming: true)
            }
        }
    }

    private func stopFallbackPolling() {
        livePollTask?.cancel()
        livePollTask = nil
    }

    private func handleLiveEnvelope(_ env: WireEnvelope, payload: ClipboardPayload) {
        guard let pairing else { return }
        if env.senderID == pairing.senderID { return }

        let previousKeys = Set(history.map { $0.remoteID ?? $0.text })
        let merged = historyStore.mergeRemoteEnvelopes(
            [(env, payload)],
            groupID: pairing.id,
            localSenderID: pairing.senderID
        )
        history = merged

        if payload.op == "delete" || payload.op == "clear" {
            return
        }
        if let incoming = merged.first(where: { $0.remoteID == env.id }) ?? merged.first,
           incoming.source == .pulled,
           !incoming.isArchived {
            let key = incoming.remoteID ?? incoming.text
            if !previousKeys.contains(key) {
                handleIncomingItem(incoming)
            }
        }
    }

    func reloadPreferencesAndHistory() {
        history = historyStore.load(groupID: pairing?.id)
        autoCaptureClipboard = historyStore.autoCaptureClipboard
        liveSyncEnabled = historyStore.liveSyncEnabled
        autoCopyIncoming = historyStore.autoCopyIncoming
        pastePermissionVerified = historyStore.pastePermissionVerified
    }

    func refreshClipboardPreview() {
        guard canAutoReadClipboard else {
            clipboardSnapshot = nil
            return
        }
        let pb = UIPasteboard.general
        if let text = pb.string, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            clipboardSnapshot = ClipboardSnapshot(text: text)
        } else if pb.hasImages, let image = pb.image, let prepared = MediaEncoding.prepareImage(image) {
            clipboardSnapshot = ClipboardSnapshot(
                imageData: prepared.data, imageMime: prepared.mime,
                imageWidth: prepared.width, imageHeight: prepared.height
            )
        } else {
            clipboardSnapshot = nil
        }
    }

    func syncHistory(detectIncoming: Bool = false) async {
        guard pairing != nil else { return }
        let previousKeys = Set(history.map { $0.remoteID ?? $0.text })
        guard let merged = try? await AirClipboardService.syncHistory() else { return }
        history = merged

        guard detectIncoming else { return }
        let unseenIncoming = merged.filter { item in
            guard item.source == .pulled, !item.isArchived else { return false }
            let key = item.remoteID ?? item.text
            return !previousKeys.contains(key)
        }
        guard let newest = unseenIncoming.first else { return }
        let age = Date().timeIntervalSince(newest.timestamp)
        if age <= Self.catchupAutoCopyWindow {
            handleIncomingItem(newest)
        } else {
            highlightedItemID = newest.id
            let count = unseenIncoming.count
            let msg = count == 1
                ? AppLanguage.text("Synced 1 missed item")
                : AppLanguage.text("Synced \(count) missed items")
            showLiveToast(msg, isIncoming: true)
        }
    }

    private func handleIncomingItem(_ item: ClipboardHistoryItem) {
        highlightedItemID = item.id
        let sender = item.deviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let message: String
        if autoCopyIncoming {
            var copied = false
            switch item.kind {
            case .text:
                UIPasteboard.general.string = item.text
                copied = true
            case .image:
                if let data = historyStore.mediaData(for: item), let img = UIImage(data: data) {
                    UIPasteboard.general.image = img
                    copied = true
                }
            case .file:
                copied = false
            }
            if copied && canAutoReadClipboard {
                refreshClipboardPreview()
            }
            if copied {
                if let sender, !sender.isEmpty {
                    message = AppLanguage.text("Received from \(sender) · Copied to iPhone")
                } else {
                    message = AppLanguage.text("Received · Copied to iPhone")
                }
            } else if let sender, !sender.isEmpty {
                message = AppLanguage.text("Received from \(sender)")
            } else {
                message = AppLanguage.text("Received new clipboard")
            }
        } else {
            if let sender, !sender.isEmpty {
                message = AppLanguage.text("Received from \(sender)")
            } else {
                message = AppLanguage.text("Received new clipboard")
            }
        }
        showLiveToast(message, isIncoming: true)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func showLiveToast(_ message: String, isIncoming: Bool = false) {
        liveToast = LiveToast(message: message, isIncoming: isIncoming)
        toastClearTask?.cancel()
        toastClearTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled, let self else { return }
            self.liveToast = nil
            self.highlightedItemID = nil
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

    // MARK: Broadcast & History Actions

    func reportEmptyClipboard() {
        alert = AppLanguage.text("Clipboard is empty.")
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }

    func push(_ text: String) async {
        let onRelayWS = isRelayWSConnected
        await run {
            let msg = try await AirClipboardService.push(text, selfOnRelayWS: onRelayWS)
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

    // Rich-media push/copy helpers live in MediaHelpers.swift.

    func toggleStar(id: UUID) {
        history = historyStore.toggleStar(id: id, groupID: pairing?.id)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func setStarred(ids: Set<UUID>, starred: Bool) {
        history = historyStore.setStarred(ids: ids, starred: starred, groupID: pairing?.id)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func toggleArchive(id: UUID) {
        history = historyStore.toggleArchive(id: id, groupID: pairing?.id)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func setArchived(ids: Set<UUID>, archived: Bool) {
        history = historyStore.setArchived(ids: ids, archived: archived, groupID: pairing?.id)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    func deleteHistoryItem(id: UUID) {
        guard let target = history.first(where: { $0.id == id }) else { return }
        history = historyStore.remove(id: id, groupID: pairing?.id)
        Task {
            _ = try? await AirClipboardService.deleteHistoryItem(target)
        }
    }

    func deleteHistoryItems(ids: Set<UUID>) {
        guard !ids.isEmpty else { return }
        let targets = history.filter { ids.contains($0.id) }
        history = historyStore.remove(ids: ids, groupID: pairing?.id)
        Task {
            for target in targets {
                _ = try? await AirClipboardService.deleteHistoryItem(target)
            }
        }
    }

    func clearHistory() {
        historyStore.clear(groupID: pairing?.id)
        history = []
        Task {
            try? await AirClipboardService.clearHistory()
        }
    }

    // MARK: Settings

    func setAutoCaptureClipboard(_ enabled: Bool) {
        historyStore.autoCaptureClipboard = enabled
        autoCaptureClipboard = enabled
        refreshClipboardPreview()
    }

    func setLiveSyncEnabled(_ enabled: Bool) {
        historyStore.liveSyncEnabled = enabled
        liveSyncEnabled = enabled
        if enabled {
            startLiveSync()
        } else {
            stopLiveSync()
        }
    }

    func setAutoCopyIncoming(_ enabled: Bool) {
        historyStore.autoCopyIncoming = enabled
        autoCopyIncoming = enabled
    }

    /// A successful test records a read, not permanent permission from iOS.
    func testPasteAndVerify() -> Bool {
        let text = UIPasteboard.general.string ?? ""
        let passed = !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        historyStore.pastePermissionVerified = passed
        pastePermissionVerified = passed
        clipboardSnapshot = nil
        if passed && autoCaptureClipboard {
            clipboardSnapshot = ClipboardSnapshot(text: text)
        }
        UINotificationFeedbackGenerator().notificationOccurred(passed ? .success : .warning)
        return passed
    }

    func reloadHistory() {
        history = historyStore.load(groupID: pairing?.id)
    }

    func run(_ op: () async throws -> String) async {
        busy = true
        defer { busy = false }
        do {
            let message = try await op()
            showLiveToast(message)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            alert = Feedback.message(for: error)
            UINotificationFeedbackGenerator().notificationOccurred(.error)
        }
    }
}
