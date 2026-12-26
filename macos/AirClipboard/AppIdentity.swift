import Foundation

/// Runtime identity helpers used to isolate Dev (`*.dev`) builds from Production builds.
enum AppIdentity {
    static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "dev.yuler.airclipboard"
    }

    static var isDevBuild: Bool {
        isDevBundleIdentifier(bundleIdentifier)
    }

    static func isDevBundleIdentifier(_ id: String?) -> Bool {
        id?.hasSuffix(".dev") == true
    }

    static var appName: String {
        isDevBuild ? "AirClipboard Dev" : "AirClipboard"
    }

    static func applicationSupportDirectoryName(isDev: Bool = isDevBuild) -> String {
        isDev ? "airclipboard-dev" : "AirClipboard"
    }

    static func previewDirectoryName(isDev: Bool = isDevBuild) -> String {
        isDev ? "AirClipboardPreview-dev" : "AirClipboardPreview"
    }
}
