import Foundation
import Sparkle

/// Bridges Sparkle 2 into SwiftUI. Updates come from the appcast at `SUFeedURL`
/// (see scripts/macos-appcast.sh). Inactive in dev builds, which carry no `SUPublicEDKey`.
///
/// This is a menu bar (LSUIElement) app, so scheduled checks use gentle reminders:
/// a found update shows a banner in the popover instead of stealing focus with a dialog.
/// Clicking the banner (or "Check for Updates…") presents Sparkle's own UI with the release notes.
@MainActor
final class AppUpdater: NSObject, ObservableObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    @Published private(set) var availableVersion: String?
    @Published private(set) var canCheck = false
    @Published var automaticallyChecks = true {
        didSet { controller?.updater.automaticallyChecksForUpdates = automaticallyChecks }
    }

    private var controller: SPUStandardUpdaterController?
    private var canCheckObservation: NSKeyValueObservation?

    var isEnabled: Bool { controller != nil }

    override init() {
        super.init()
        let key = Bundle.main.object(forInfoDictionaryKey: "SUPublicEDKey") as? String ?? ""
        let underTest = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        guard !AppIdentity.isDevBuild, !key.isEmpty, !underTest else { return }
        let c = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: self)
        controller = c
        automaticallyChecks = c.updater.automaticallyChecksForUpdates
        canCheckObservation = c.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] u, _ in
            let can = u.canCheckForUpdates
            Task { @MainActor in self?.canCheck = can }
        }
    }

    func checkForUpdates() { controller?.checkForUpdates(nil) }

    // MARK: SPUUpdaterDelegate

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let v = item.displayVersionString
        Task { @MainActor in self.availableVersion = v }
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Task { @MainActor in self.availableVersion = nil }
    }

    // MARK: SPUStandardUserDriverDelegate

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Scheduled (non-user-initiated) updates are announced by the popover banner, not a dialog.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool {
        immediateFocus
    }
}
