import Foundation
import ServiceManagement

/// Manages the macOS Launch-at-Login registration for the AirClipboard app.
protocol LoginItemManaging {
    var isEnabled: Bool { get }
    var requiresApproval: Bool { get }
    func setEnabled(_ enabled: Bool) throws
}

struct LoginItemManager: LoginItemManaging {
    private var service: SMAppService { .mainApp }

    var isEnabled: Bool { service.status == .enabled }
    var requiresApproval: Bool { service.status == .requiresApproval }

    func setEnabled(_ enabled: Bool) throws {
        if enabled {
            if service.status != .enabled {
                try service.register()
            }
        } else {
            if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
        }
    }
}
