import Foundation
import UserNotifications

/// Receive notifications carry sender + route only, never clipboard text.
enum Notifier {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert]) { _, _ in }
    }

    static func body(sender: String, route: String) -> String {
        let who = sender.isEmpty ? String(localized: "another device") : sender
        return String(localized: "From \(who) via \(routeLabel(route))")
    }

    static func notifyReceived(sender: String, route: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Clipboard received")
        content.body = body(sender: sender, route: route)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    static func notifyPeerConnected(sender: String, route: String) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Device connected")
        let who = sender.isEmpty ? String(localized: "A device") : sender
        content.body = String(localized: "\(who) connected via \(routeLabel(route))")
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

func routeLabel(_ route: String) -> String {
    switch route {
    case "direct": return String(localized: "LAN Direct")
    case "relay", "relay_connected": return String(localized: "Relay")
    case "direct+relay": return String(localized: "Direct + Relay")
    case "guest": return String(localized: "Guest")
    default: return route.isEmpty ? String(localized: "Idle") : route
    }
}
