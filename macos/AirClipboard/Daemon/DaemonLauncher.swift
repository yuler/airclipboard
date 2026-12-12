import Foundation
import ServiceManagement

/// Registers the bundled airclipboard daemon as a per-user LaunchAgent (ADR 0005).
struct DaemonLauncher {
    static let plistName = "dev.yuler.airclipboard.daemon.plist"
    private var service: SMAppService { .agent(plistName: Self.plistName) }

    var requiresApproval: Bool { service.status == .requiresApproval }

    func register() throws {
        if service.status != .enabled { try service.register() }
    }

    /// Restart so a bundled daemon takes over the socket from an incompatible one.
    func replace() throws {
        try? service.unregister()
        try service.register()
    }

    func unregister() throws { try service.unregister() }
}

enum AttachDecision: Equatable {
    case use
    case incompatible
    case startBundled
}

/// Pure attach policy: compatible daemon -> use; wrong api_version -> offer replace; none -> start bundled.
func decideAttach(_ probe: Result<DaemonStatus, DaemonError>) -> AttachDecision {
    switch probe {
    case .success(let st): return st.apiVersion == supportedAPIVersion ? .use : .incompatible
    case .failure: return .startBundled
    }
}
