import Foundation

/// Socket API version this shell speaks (spec/PROTOCOL.md §6).
let supportedAPIVersion = 2

struct DaemonStatus: Codable, Equatable {
    var apiVersion: Int
    var daemonVersion: String
    var paired: Bool
    var connected: Bool
    var paused: Bool
    var route: String
    var deviceName: String
    var lastSyncUnix: Int64?
    var lastSyncSender: String?

    enum CodingKeys: String, CodingKey {
        case apiVersion = "api_version", daemonVersion = "daemon_version"
        case paired, connected, paused, route
        case deviceName = "device_name", lastSyncUnix = "last_sync_unix", lastSyncSender = "last_sync_sender"
    }
}

struct RecentPayload: Codable, Equatable, Identifiable {
    var id: String
    var text: String
    var sender: String
    var direction: String
    var route: String
    var ts: Int64
}

struct DaemonEvent: Codable, Equatable {
    var type: String
    var sender: String?
    var route: String?
    var reason: String?
    var size: Int?
    var ts: Int64?
}

enum DaemonError: Error, Equatable {
    case unreachable
    case http(Int)
    case malformed
}

func defaultSocketPath(env: [String: String] = ProcessInfo.processInfo.environment) -> String {
    if let p = env["AIRCLIP_SOCKET"], !p.isEmpty { return p }
    let state = env["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : $0 }
        ?? (NSHomeDirectory() as NSString).appendingPathComponent(".local/state")
    return (state as NSString).appendingPathComponent("airclipboard/daemon.sock")
}
