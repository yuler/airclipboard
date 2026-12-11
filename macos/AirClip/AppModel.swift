import SwiftUI
import UserNotifications

enum Attachment: Equatable {
    case connecting
    case attached
    case incompatible(daemonVersion: String)
    case failed(String)
}

@MainActor
final class AppModel: ObservableObject {
    @Published var attachment: Attachment = .connecting
    @Published var status: DaemonStatus?
    @Published var recent: [RecentPayload] = []

    private let client: DaemonClient
    private let launcher = DaemonLauncher()
    private var eventsTask: Task<Void, Never>?

    var paused: Bool { status?.paused ?? false }

    init(client: DaemonClient = DaemonClient()) {
        self.client = client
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
            do { try launcher.register() } catch {
                attachment = .failed(error.localizedDescription); return
            }
            for _ in 0..<20 {
                try? await Task.sleep(nanoseconds: 250_000_000)
                if case .success = await Task.detached(operation: { Self.probe(c) }).value {
                    await finishAttach(); return
                }
            }
            attachment = .failed(launcher.requiresApproval
                ? String(localized: "Allow AirClip in System Settings › General › Login Items.")
                : String(localized: "The AirClip daemon did not start."))
        }
    }

    func replaceDaemon() async {
        do { try launcher.replace() } catch { attachment = .failed(error.localizedDescription); return }
        try? await Task.sleep(nanoseconds: 800_000_000)
        await attach()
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
        let result = await Task.detached { (try? c.status(), try? c.recent()) }.value
        if let st = result.0 { status = st }
        if let r = result.1 { recent = r }
    }

    private func handle(_ ev: DaemonEvent) async {
        if ev.type == "clipboard_received" || ev.type == "guest_received" {
            Notifier.notifyReceived(sender: ev.sender ?? "", route: ev.route ?? "")
        }
        await refresh()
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
    func push() { perform { try $0.push() } }
    func pull() { perform { try $0.pull() } }
    func write(_ item: RecentPayload) { let id = item.id; perform { try $0.writeRecent(id: id) } }

    func stopSyncingAndQuit() {
        try? launcher.unregister()
        NSApplication.shared.terminate(nil)
    }

    func quit() { NSApplication.shared.terminate(nil) }
}
