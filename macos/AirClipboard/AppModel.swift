import AppKit
import SwiftUI
import UserNotifications

enum Attachment: Equatable {
    case connecting
    case attached
    case incompatible(daemonVersion: String)
    case failed(String)
}

enum PopoverScreen: Equatable {
    case main
    case pair
    case guest
}

@MainActor
final class AppModel: ObservableObject {
    @Published var attachment: Attachment = .connecting
    @Published var screen: PopoverScreen = .main
    @Published var status: DaemonStatus?
    @Published var recent: [RecentPayload] = []
    @Published var guests: [GuestSession] = []
    @Published var pairingURI: String?
    @Published var latestSkipWarning: SkipWarning?

    @Published var pairingError: String?
    @Published var guestError: String?
    @Published var loginItemError: String?
    @Published var configError: String?
    @Published var configSavedNotice: String?
    @Published var broadcastNotice: String?
    @Published var isBusy = false
    @Published var launchAtLogin = false
    var onBroadcastFeedback: ((BroadcastFeedback) -> Void)?

    let client: DaemonClient
    private let launcher: DaemonLaunching
    private let loginItem: LoginItemManaging
    weak var history: ClipboardHistoryStore?
    private let pollIntervalNanoseconds: UInt64
    private let launchAgentPollAttempts: Int
    private let fallbackPollAttempts: Int
    private var eventsTask: Task<Void, Never>?
    var loadingThumbnails: Set<String> = []

    var paused: Bool { status?.paused ?? false }
    var loginItemRequiresApproval: Bool { loginItem.requiresApproval }

    init(
        client: DaemonClient = DaemonClient(),
        launcher: DaemonLaunching = DaemonLauncher(),
        loginItem: LoginItemManaging = LoginItemManager(),
        history: ClipboardHistoryStore? = nil,
        pollIntervalNanoseconds: UInt64 = 250_000_000,
        launchAgentPollAttempts: Int = 8,
        fallbackPollAttempts: Int = 12
    ) {
        self.client = client
        self.launcher = launcher
        self.loginItem = loginItem
        self.history = history
        self.pollIntervalNanoseconds = pollIntervalNanoseconds
        self.launchAgentPollAttempts = launchAgentPollAttempts
        self.fallbackPollAttempts = fallbackPollAttempts
        self.launchAtLogin = loginItem.isEnabled
        // Unit tests host the app; don't touch the real daemon or notifications there.
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
        Notifier.requestAuthorization()
        Task { await attach() }
    }

    // MARK: Attach

    func attach() async {
        attachment = .connecting
        let c = client
        let probe = await Task.detached { Self.probe(c) }.value
        switch decideAttach(probe) {
        case .use:
            await finishAttach()
        case .incompatible:
            if case .success(let st) = probe { attachment = .incompatible(daemonVersion: st.daemonVersion) }
        case .startBundled:
            var launchAgentError: Error?
            do {
                try launcher.registerLaunchAgent()
            } catch {
                launchAgentError = error
            }

            if launchAgentError == nil && !launcher.requiresApproval {
                if await waitForDaemon(attempts: launchAgentPollAttempts) {
                    await finishAttach()
                    return
                }
            }

            do {
                try launcher.launchFallbackProcess()
            } catch {
                if launcher.requiresApproval {
                    attachment = .failed(String(localized: "Allow AirClipboard in System Settings › General › Login Items."))
                } else {
                    attachment = .failed(error.localizedDescription)
                }
                return
            }

            if await waitForDaemon(attempts: fallbackPollAttempts) {
                await finishAttach()
                return
            }

            attachment = .failed(launcher.requiresApproval
                ? String(localized: "Allow AirClipboard in System Settings › General › Login Items.")
                : String(localized: "The AirClipboard daemon did not start."))
        }
    }

    func startOrRestartDaemon() async {
        switch attachment {
        case .attached:
            launcher.terminateFallbackProcess()
            try? launcher.replaceLaunchAgent()
            try? await Task.sleep(nanoseconds: pollIntervalNanoseconds * 2)
            await attach()
        case .incompatible:
            await replaceDaemon()
        case .connecting, .failed:
            await attach()
        }
    }

    func replaceDaemon() async {
        do { try launcher.replaceLaunchAgent() } catch {
            do { try launcher.launchFallbackProcess() } catch {
                attachment = .failed(error.localizedDescription)
                return
            }
        }
        try? await Task.sleep(nanoseconds: pollIntervalNanoseconds * 3)
        await attach()
    }

    private func waitForDaemon(attempts: Int) async -> Bool {
        let c = client
        for _ in 0..<attempts {
            if pollIntervalNanoseconds > 0 {
                try? await Task.sleep(nanoseconds: pollIntervalNanoseconds)
            }
            let probe = await Task.detached { Self.probe(c) }.value
            if case .success(let st) = probe, st.apiVersion == supportedAPIVersion {
                return true
            }
        }
        return false
    }

    private nonisolated static func probe(_ c: DaemonClient) -> Result<DaemonStatus, DaemonError> {
        do { return .success(try c.status()) } catch { return .failure((error as? DaemonError) ?? .unreachable) }
    }

    private func finishAttach() async {
        attachment = .attached
        await refresh()
        eventsTask?.cancel()
        let stream = client.events()
        eventsTask = Task { [weak self] in
            for await ev in stream { await self?.handle(ev) }
        }
    }

    // MARK: State

    func refresh() async {
        let c = client
        let result = await Task.detached { (try? c.status(), try? c.recent(), try? c.listGuests()) }.value
        if let st = result.0 {
            status = st
            history?.updateLocalSourceName(st.deviceName)
        }
        if let r = result.1 {
            recent = r
            history?.syncFromSharedGroup(r)
            prefetchThumbnails(for: r)
        }
        if let g = result.2 { guests = g }
    }

    func handle(_ ev: DaemonEvent) async {
        if let warning = SkipWarning.from(ev) {
            latestSkipWarning = warning
            return
        }
        if ev.type == "clipboard_received" || ev.type == "guest_received" {
            Notifier.notifyReceived(sender: ev.sender ?? "", route: ev.route ?? "")
        } else if ev.type == "peer_connected" {
            Notifier.notifyPeerConnected(sender: ev.sender ?? "", route: ev.route ?? "direct")
        }
        await refresh()
    }

    func dismissSkipWarning() {
        latestSkipWarning = nil
    }

    // MARK: Actions (errors surface through the next status refresh)

    private func perform(_ op: @escaping @Sendable (DaemonClient) throws -> Void) {
        let c = client
        Task {
            _ = await Task.detached { try? op(c) }.value
            await refresh()
        }
    }

    func togglePause() { let p = paused; perform { p ? try $0.resume() : try $0.pause() } }
    func push() { broadcast() }
    func pull() { perform { try $0.syncHistory() } }
    func write(_ item: RecentPayload) { let id = item.id; perform { try $0.writeRecent(id: id) } }
    // Media thumbnails, write-and-wait, and image saving live in AppModel+Media.swift.

    func broadcast(showHUD: Bool = false) {
        if attachment != .attached {
            if showHUD {
                onBroadcastFeedback?(BroadcastFeedback(
                    succeeded: false,
                    title: String(localized: "Broadcast failed"),
                    detail: String(localized: "Daemon is not running.")
                ))
            }
            return
        }
        if let st = status, !st.paired {
            if showHUD {
                onBroadcastFeedback?(BroadcastFeedback(
                    succeeded: false,
                    title: String(localized: "Broadcast failed"),
                    detail: String(localized: "Not paired to a group.")
                ))
            }
            return
        }
        let c = client
        Task {
            let result: Result<Void, Error> = await Task.detached {
                Result { try c.push() }
            }.value
            await refresh()
            switch result {
            case .success:
                let group = status?.activeGroupName ?? String(localized: "Group")
                let message = String(localized: "Broadcast to \(group)")
                broadcastNotice = message
                if showHUD {
                    onBroadcastFeedback?(BroadcastFeedback(succeeded: true, title: message))
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if broadcastNotice == message {
                    broadcastNotice = nil
                }
            case .failure(let err):
                let detail = Self.broadcastErrorMessage(err)
                if showHUD {
                    onBroadcastFeedback?(BroadcastFeedback(
                        succeeded: false,
                        title: String(localized: "Broadcast failed"),
                        detail: detail
                    ))
                }
            }
        }
    }

    func broadcastHistoryItem(_ item: HistoryItem, store: ClipboardHistoryStore) async -> Result<String, Error> {
        if attachment != .attached {
            return .failure(NSError(
                domain: "AirClipboard",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Daemon is not running.")]
            ))
        }
        if let st = status, !st.paired {
            return .failure(NSError(
                domain: "AirClipboard",
                code: 2,
                userInfo: [NSLocalizedDescriptionKey: String(localized: "Not paired to a group.")]
            ))
        }

        let c = client
        let imageData = item.kind == .image ? store.imageData(for: item) : nil
        let imagePath = item.imagePath
        let mime = item.mime ?? "image/png"
        let filename = item.filename ?? ""

        let pushResult: Result<Void, Error> = await Task.detached {
            Result {
                if item.isSynced, let remoteID = item.remoteID {
                    try c.rebroadcastRecent(id: remoteID)
                    return
                }
                switch item.kind {
                case .text:
                    try c.push(text: item.text)
                case .image:
                    if let path = imagePath, FileManager.default.fileExists(atPath: path) {
                        try c.pushImage(path: path, mime: mime, filename: filename)
                    } else if let data = imageData {
                        try c.pushImage(data: data, mime: mime, filename: filename)
                    } else {
                        throw NSError(
                            domain: "AirClipboard",
                            code: 3,
                            userInfo: [NSLocalizedDescriptionKey: String(localized: "Image data is no longer available.")]
                        )
                    }
                case .file:
                    throw NSError(
                        domain: "AirClipboard",
                        code: 4,
                        userInfo: [NSLocalizedDescriptionKey: String(localized: "File broadcast is not supported from history.")]
                    )
                }
            }
        }.value

        await refresh()
        switch pushResult {
        case .success:
            let group = status?.activeGroupName ?? String(localized: "Group")
            return .success(String(localized: "Broadcast to \(group)"))
        case .failure(let err):
            let detail = Self.broadcastErrorMessage(err)
            return .failure(NSError(
                domain: "AirClipboard",
                code: 5,
                userInfo: [NSLocalizedDescriptionKey: detail]
            ))
        }
    }

    func deleteRecent(id: String) {
        recent.removeAll { $0.id == id }
        history?.syncFromSharedGroup(recent)
        perform { try $0.deleteRecent(id: id) }
    }

    func clearHistory() {
        recent.removeAll()
        history?.syncFromSharedGroup([])
        perform { try $0.clearRecent() }
    }

    func createGroup(name: String) async {
        pairingError = nil
        isBusy = true
        defer { isBusy = false }
        let c = client
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let res: Result<DaemonStatus, Error> = await Task.detached {
            Result { try c.createOrJoinGroup(name: trimmed.isEmpty ? nil : trimmed) }
        }.value
        switch res {
        case .success(let st):
            status = st
            pairingURI = nil
            await refresh()
            await loadPairingURI()
            screen = .pair
        case .failure(let err):
            pairingError = Self.errorMessage(err)
        }
    }

    func joinGroup(uri: String) async {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            pairingError = String(localized: "Enter a Pairing URI.")
            return
        }
        pairingError = nil
        isBusy = true
        defer { isBusy = false }
        let c = client
        let res: Result<DaemonStatus, Error> = await Task.detached {
            Result { try c.createOrJoinGroup(uri: trimmed) }
        }.value
        switch res {
        case .success(let st):
            status = st
            pairingURI = nil
            await refresh()
            screen = .main
        case .failure(let err):
            pairingError = Self.errorMessage(err)
        }
    }

    func switchGroup(id: String) {
        let c = client
        Task {
            if let st = await Task.detached(operation: { try? c.switchGroup(id: id) }).value {
                status = st
                pairingURI = nil
                await refresh()
            }
        }
    }

    func deleteGroup(id: String) {
        let c = client
        Task {
            if let st = await Task.detached(operation: { try? c.deleteGroup(id: id) }).value {
                status = st
                pairingURI = nil
                await refresh()
            }
        }
    }

    func setAutoBroadcast(_ enabled: Bool) {
        Task {
            _ = await updateConfig(
                deviceName: nil,
                listenAddr: nil,
                relayUrl: nil,
                relayToken: nil,
                autoBroadcast: enabled
            )
        }
    }

    func setAutoWriteClipboard(_ enabled: Bool) {
        Task {
            _ = await updateConfig(
                deviceName: nil,
                listenAddr: nil,
                relayUrl: nil,
                relayToken: nil,
                autoWriteClipboard: enabled
            )
        }
    }

    // MARK: Pairing

    func initNewChannel() async {
        pairingError = nil
        isBusy = true
        defer { isBusy = false }
        let c = client
        let res: Result<DaemonStatus, Error> = await Task.detached {
            Result { try c.initNew() }
        }.value
        switch res {
        case .success(let st):
            status = st
            await refresh()
            await loadPairingURI()
            screen = .pair
        case .failure(let err):
            pairingError = Self.errorMessage(err)
        }
    }

    func pair(uri: String) async {
        let trimmed = uri.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            pairingError = String(localized: "Enter a Pairing URI.")
            return
        }
        pairingError = nil
        isBusy = true
        defer { isBusy = false }
        let c = client
        let res: Result<DaemonStatus, Error> = await Task.detached {
            Result { try c.pair(uri: trimmed) }
        }.value
        switch res {
        case .success(let st):
            status = st
            pairingURI = nil
            latestSkipWarning = nil
            await refresh()
            screen = .main
        case .failure(let err):
            if case DaemonError.http(400) = err {
                pairingError = String(localized: "Invalid Pairing URI.")
            } else {
                pairingError = Self.errorMessage(err)
            }
        }
    }

    func loadPairingURI() async {
        pairingError = nil
        let c = client
        let res: Result<String, Error> = await Task.detached {
            Result { try c.pairingURI() }
        }.value
        switch res {
        case .success(let uri):
            pairingURI = uri
        case .failure(let err):
            pairingURI = nil
            pairingError = Self.errorMessage(err)
        }
    }

    func resetKey() async {
        pairingError = nil
        isBusy = true
        defer { isBusy = false }
        let c = client
        let res: Result<DaemonStatus, Error> = await Task.detached {
            Result { try c.reset() }
        }.value
        switch res {
        case .success(let st):
            status = st
            latestSkipWarning = nil
            await refresh()
            await loadPairingURI()
        case .failure(let err):
            pairingError = Self.errorMessage(err)
        }
    }

    // MARK: Guest

    func refreshGuests() async {
        let c = client
        if let g = await Task.detached(operation: { try? c.listGuests() }).value {
            guests = g
        }
    }

    func createGuest(mode: GuestMode) async {
        guestError = nil
        isBusy = true
        defer { isBusy = false }
        let c = client
        let res: Result<GuestSession, Error> = await Task.detached {
            Result { try c.createGuest(mode: mode) }
        }.value
        switch res {
        case .success(let session):
            guests.removeAll { $0.channelId == session.channelId }
            guests.insert(session, at: 0)
        case .failure(let err):
            guestError = Self.errorMessage(err)
        }
    }

    func closeGuest(_ session: GuestSession) async {
        guestError = nil
        isBusy = true
        defer { isBusy = false }
        let c = client
        let id = session.channelId
        let res: Result<Void, Error> = await Task.detached {
            Result { try c.closeGuest(channelId: id) }
        }.value
        switch res {
        case .success:
            guests.removeAll { $0.channelId == id }
        case .failure(let err):
            if case DaemonError.http(404) = err {
                guests.removeAll { $0.channelId == id }
            } else {
                guestError = Self.errorMessage(err)
            }
        }
    }

    // MARK: Settings

    func refreshLoginItem() {
        launchAtLogin = loginItem.isEnabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        loginItemError = nil
        do {
            try loginItem.setEnabled(enabled)
            launchAtLogin = loginItem.isEnabled
        } catch {
            launchAtLogin = loginItem.isEnabled
            loginItemError = error.localizedDescription
        }
    }

    func updateConfig(
        deviceName: String?,
        listenAddr: String?,
        relayUrl: String?,
        relayToken: String?,
        groupName: String? = nil,
        autoBroadcast: Bool? = nil,
        autoWriteClipboard: Bool? = nil
    ) async -> Bool {
        configError = nil
        configSavedNotice = nil
        isBusy = true
        defer { isBusy = false }
        let c = client
        let res: Result<DaemonStatus, Error> = await Task.detached {
            Result {
                try c.updateConfig(
                    deviceName: deviceName,
                    listenAddr: listenAddr,
                    relayUrl: relayUrl,
                    relayToken: relayToken,
                    groupName: groupName,
                    autoBroadcast: autoBroadcast,
                    autoWriteClipboard: autoWriteClipboard
                )
            }
        }.value
        switch res {
        case .success(let st):
            status = st
            await refresh()
            if screen == .pair {
                await loadPairingURI()
            }
            configSavedNotice = String(localized: "Settings saved and applied.")
            return true
        case .failure(let err):
            configError = Self.errorMessage(err)
            return false
        }
    }

    // MARK: Utilities & Quit

    func copyToClipboard(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    func stopSyncingAndQuit() {
        launcher.terminateFallbackProcess()
        try? launcher.unregisterLaunchAgent()
        NSApplication.shared.terminate(nil)
    }

    func quit() { NSApplication.shared.terminate(nil) }

    static func broadcastErrorMessage(_ err: Error) -> String {
        errorMessage(err)
    }

    static func errorMessage(_ err: Error) -> String {
        switch err {
        case DaemonError.unreachable:
            return String(localized: "Cannot reach the AirClipboard daemon.")
        case DaemonError.http(let code):
            return friendlyHTTPMessage(statusCode: code)
        case DaemonError.serverError(let code, let raw):
            return formatServerError(statusCode: code, raw: raw)
        case DaemonError.malformed:
            return String(localized: "Unexpected response from daemon.")
        default:
            return err.localizedDescription
        }
    }

    private static func formatServerError(statusCode: Int, raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return friendlyHTTPMessage(statusCode: statusCode)
        }
        let lower = trimmed.lowercased()
        if lower.contains("clipboard is empty") {
            return String(localized: "Clipboard is empty.")
        }
        if lower.contains("not paired") || lower.contains("unpaired") {
            return String(localized: "Not paired to a group.")
        }
        if looksLikeHTMLOrRawHTTP(lower, trimmed: trimmed) {
            return friendlyHTTPMessage(statusCode: statusCode)
        }
        return trimmed
    }

    private static func looksLikeHTMLOrRawHTTP(_ lower: String, trimmed: String) -> Bool {
        let htmlMarkers = ["<!doctype", "<html", "<head", "<body", "<title", "<div", "<p>", "<h1", "<h2", "</"]
        if htmlMarkers.contains(where: { lower.contains($0) }) {
            return true
        }
        let rawHTTPMarkers = [
            "404 page not found",
            "404 not found",
            "502 bad gateway",
            "503 service unavailable",
            "504 gateway timeout",
            "500 internal server error",
            "method not allowed",
        ]
        if rawHTTPMarkers.contains(where: { lower.contains($0) }) {
            return true
        }
        if trimmed.count > 200 || trimmed.contains("\n") {
            return true
        }
        return false
    }

    private static func friendlyHTTPMessage(statusCode: Int) -> String {
        switch statusCode {
        case 401, 403:
            return String(localized: "Access denied (\(statusCode)). Check your relay token.")
        case 404:
            return String(localized: "Service endpoint not found (404). Check your relay URL or update the daemon.")
        case 408, 504:
            return String(localized: "Request timed out (\(statusCode)). Please try again.")
        case 413:
            return String(localized: "Payload is too large to sync.")
        case 500...599:
            return String(localized: "Service temporarily unavailable (\(statusCode)).")
        default:
            return String(localized: "Daemon returned HTTP \(statusCode).")
        }
    }
}
