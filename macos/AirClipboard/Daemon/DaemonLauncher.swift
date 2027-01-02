import Foundation
import ServiceManagement

enum DaemonLaunchError: LocalizedError, Equatable {
    case binaryNotFound

    var errorDescription: String? {
        switch self {
        case .binaryNotFound:
            return String(localized: "Bundled AirClipboard daemon binary was not found.")
        }
    }
}

/// Manages starting and stopping the bundled AirClipboard daemon via LaunchAgent with direct-process fallback.
protocol DaemonLaunching: AnyObject {
    var requiresApproval: Bool { get }
    var isLaunchAgentEnabled: Bool { get }
    func registerLaunchAgent() throws
    func launchFallbackProcess() throws
    func terminateFallbackProcess()
    func replaceLaunchAgent() throws
    func unregisterLaunchAgent() throws
}

/// Registers the bundled airclipboard daemon as a per-user LaunchAgent (ADR 0005),
/// falling back to launching the bundled binary directly when SMAppService cannot start it.
final class DaemonLauncher: DaemonLaunching {
    static let plistName = "dev.yuler.airclipboard.daemon.plist"

    private let lock = NSLock()
    private var fallbackProcess: Process?

    private var service: SMAppService { .agent(plistName: Self.plistName) }

    var requiresApproval: Bool { service.status == .requiresApproval }
    var isLaunchAgentEnabled: Bool { service.status == .enabled }

    static func resolveDaemonBinaryURL(
        bundleURL: URL = Bundle.main.bundleURL,
        homeDirectory: String = NSHomeDirectory(),
        allowLocalBinFallback: Bool = AppIdentity.isDevBuild,
        fileManager: FileManager = .default
    ) -> URL? {
        var candidates = [
            bundleURL.appendingPathComponent("Contents/Helpers/airclipboard"),
        ]
        // Only allow falling back to user-writable ~/.local/bin in dev builds so signed
        // release bundles never execute an untrusted binary inheriting TCC grants.
        if allowLocalBinFallback {
            candidates.append(
                URL(fileURLWithPath: homeDirectory).appendingPathComponent(".local/bin/airclipboard")
            )
        }
        return candidates.first { fileManager.isExecutableFile(atPath: $0.path) }
    }

    func registerLaunchAgent() throws {
        if service.status != .enabled && service.status != .requiresApproval {
            try service.register()
        }
    }

    func launchFallbackProcess() throws {
        lock.lock()
        defer { lock.unlock() }
        if let existing = fallbackProcess, existing.isRunning {
            return
        }

        guard let binaryURL = Self.resolveDaemonBinaryURL() else {
            throw DaemonLaunchError.binaryNotFound
        }

        let process = Process()
        process.executableURL = binaryURL
        process.arguments = ["daemon"]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        try process.run()
        fallbackProcess = process
    }

    func terminateFallbackProcess() {
        lock.lock()
        let process = fallbackProcess
        fallbackProcess = nil
        lock.unlock()

        if let process, process.isRunning {
            process.terminate()
        }
    }

    /// Stops any running `airclipboard daemon` (including one owned by another app bundle's
    /// LaunchAgent or started from the CLI) so the bundled daemon can bind the socket cleanly.
    static func terminateExternalDaemons() {
        let uid = getuid()
        runBestEffort("/bin/launchctl", arguments: ["bootout", "gui/\(uid)/dev.yuler.airclipboard.daemon"])
        runBestEffort("/usr/bin/pkill", arguments: ["-TERM", "-f", "airclipboard daemon"])
    }

    private static func runBestEffort(_ path: String, arguments: [String]) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: path)
        proc.arguments = arguments
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try? proc.run()
        proc.waitUntilExit()
    }

    /// Restart so a bundled daemon takes over the socket from an incompatible one.
    func replaceLaunchAgent() throws {
        terminateFallbackProcess()
        try? service.unregister()
        Self.terminateExternalDaemons()
        try service.register()
    }

    func unregisterLaunchAgent() throws {
        terminateFallbackProcess()
        try service.unregister()
    }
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
