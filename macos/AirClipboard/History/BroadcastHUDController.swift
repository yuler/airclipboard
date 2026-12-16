import AppKit
import SwiftUI

struct BroadcastFeedback: Equatable {
    let succeeded: Bool
    let title: String
    let detail: String?

    init(succeeded: Bool, title: String, detail: String? = nil) {
        self.succeeded = succeeded
        self.title = title
        self.detail = detail
    }
}

private final class NonActivatingHUDPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct BroadcastHUDView: View {
    let feedback: BroadcastFeedback

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: feedback.succeeded ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(feedback.succeeded ? Color.green : Color.orange)

            VStack(alignment: .leading, spacing: 1) {
                Text(feedback.title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)

                if let detail = feedback.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: Capsule())
        .overlay(
            Capsule()
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5)
        )
        .shadow(color: .black.opacity(0.18), radius: 12, x: 0, y: 4)
        .padding(14) // Room for shadow inside the borderless panel
        .fixedSize()
    }
}

/// Lightweight non-activating HUD pill shown when global broadcast shortcuts fire.
@MainActor
final class BroadcastHUDController {
    private var panel: NonActivatingHUDPanel?
    private var dismissTask: Task<Void, Never>?
    private let displayDurationNanoseconds: UInt64

    init(displayDurationNanoseconds: UInt64 = 1_500_000_000) {
        self.displayDurationNanoseconds = displayDurationNanoseconds
    }

    func show(_ feedback: BroadcastFeedback) {
        dismissTask?.cancel()

        let panel = ensurePanel()
        let hosting = NSHostingView(rootView: BroadcastHUDView(feedback: feedback))
        let fitting = hosting.fittingSize
        hosting.frame = NSRect(origin: .zero, size: fitting)
        panel.contentView = hosting
        panel.setContentSize(fitting)
        position(panel)

        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            panel.animator().alphaValue = 1
        }

        let duration = displayDurationNanoseconds
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: duration)
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func hide() {
        dismissTask?.cancel()
        dismissTask = nil
        guard let panel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            panel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor [weak panel] in
                if let panel, panel.alphaValue == 0 {
                    panel.orderOut(nil)
                }
            }
        })
    }

    private func ensurePanel() -> NonActivatingHUDPanel {
        if let panel { return panel }
        let panel = NonActivatingHUDPanel(
            contentRect: NSRect(x: 0, y: 0, width: 220, height: 64),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        self.panel = panel
        return panel
    }

    private func position(_ panel: NSPanel) {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            panel.center()
            return
        }
        let size = panel.frame.size
        let x = visible.midX - size.width / 2
        let y = visible.minY + max(48, visible.height * 0.12)
        panel.setFrameOrigin(NSPoint(x: round(x), y: round(y)))
    }
}
