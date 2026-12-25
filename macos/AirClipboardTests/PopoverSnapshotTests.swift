import AppKit
import SwiftUI
import XCTest
@testable import AirClipboard

final class PopoverSnapshotTests: XCTestCase {
    @MainActor
    func testRenderPopoverSnapshots() throws {
        let outputDir = ProcessInfo.processInfo.environment["AIRCLIPBOARD_SNAPSHOT_DIR"]
            ?? "/tmp/airclipboard-snapshots"
        let outURL = URL(fileURLWithPath: outputDir, isDirectory: true)
        try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

        let suite = "dev.yuler.airclipboard.snapshot.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }

        let tempStorage = FileManager.default.temporaryDirectory
            .appendingPathComponent("airclipboard-snap-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempStorage) }

        let history = ClipboardHistoryStore(
            storageURL: tempStorage,
            userDefaults: defaults,
            localSourceName: "MacBook Pro",
            startMonitoring: false
        )
        history.thumbnails["img-1"] = Self.makeSampleThumbnail(
            size: NSSize(width: 48, height: 48),
            background: NSColor(calibratedRed: 0.95, green: 0.96, blue: 0.98, alpha: 1),
            accent: NSColor(calibratedRed: 0.25, green: 0.45, blue: 0.92, alpha: 1)
        )
        history.thumbnails["img-2"] = Self.makeSampleThumbnail(
            size: NSSize(width: 48, height: 48),
            background: NSColor(calibratedRed: 0.12, green: 0.14, blue: 0.19, alpha: 1),
            accent: NSColor(calibratedRed: 0.42, green: 0.72, blue: 0.96, alpha: 1)
        )

        let now = Int64(Date().timeIntervalSince1970)
        let model = AppModel(
            client: DaemonClient(socketPath: "/tmp/ac-snapshot-unused.sock"),
            history: history
        )
        model.attachment = .attached
        model.screen = .main
        model.status = DaemonStatus(
            apiVersion: supportedAPIVersion,
            daemonVersion: "0.1.0",
            paired: true,
            connected: false,
            paused: false,
            route: "direct",
            relayUrl: nil,
            relayTokenSet: false,
            listenAddr: nil,
            directAddr: "192.168.1.10:47892",
            directReady: true,
            directError: nil,
            lanIp: "192.168.1.10",
            deviceName: "MacBook Pro",
            groupName: "Personal",
            activeGroupId: "grp-1",
            groups: [
                GroupSummary(id: "grp-1", name: "Personal", channelPrefix: nil, relayUrl: nil, active: true),
                GroupSummary(id: "grp-2", name: "Work", channelPrefix: nil, relayUrl: nil, active: false),
            ],
            autoBroadcast: true,
            autoWriteClipboard: true,
            lastSyncUnix: now - 43,
            lastSyncSender: "iPhone 14 Pro",
            peers: [
                PeerInfo(senderId: "ios-1", name: "iPhone 14 Pro", route: "direct", lastSeenUnix: now - 43)
            ]
        )
        model.recent = [
            RecentPayload(
                id: "img-1",
                kind: "image",
                mime: "image/png",
                filename: "Photo.png",
                byteSize: 792_166,
                width: 1179,
                height: 2556,
                sender: "iPhone 14 Pro",
                direction: "received",
                route: "direct",
                ts: now - 43
            ),
            RecentPayload(
                id: "img-2",
                kind: "image",
                mime: "image/png",
                filename: nil,
                byteSize: 29_594,
                width: 411,
                height: 233,
                sender: "MacBook Pro",
                direction: "sent",
                route: "direct",
                ts: now - 68
            ),
            RecentPayload(
                id: "txt-3",
                kind: "text",
                text: "https://github.com/yuler/airclipboard/pull/87",
                sender: "MacBook Pro",
                direction: "sent",
                route: "direct",
                ts: now - 180
            ),
        ]

        let updater = AppUpdater()
        let hotKey = HotKeyManager(userDefaults: defaults, registerSystemHotKey: false)

        let popover = PopoverView(
            model: model,
            history: history,
            updater: updater,
            hotKey: hotKey,
            onOpenSettings: {},
            onOpenHistory: {},
            onPreviewImage: { _ in }
        )

        try Self.capture(
            view: popover,
            appearanceName: .darkAqua,
            colorScheme: .dark,
            to: outURL.appendingPathComponent("popover-dark.png")
        )
        try Self.capture(
            view: popover,
            appearanceName: .aqua,
            colorScheme: .light,
            to: outURL.appendingPathComponent("popover-light.png")
        )
    }

    @MainActor
    private static func capture<V: View>(
        view: V,
        appearanceName: NSAppearance.Name,
        colorScheme: ColorScheme,
        to url: URL
    ) throws {
        let appearance = NSAppearance(named: appearanceName)!
        let framed = view
            .background(Color(nsColor: .windowBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
            )
            .padding(12)
            .environment(\.colorScheme, colorScheme)

        let hosting = NSHostingView(rootView: framed)
        hosting.appearance = appearance
        let size = hosting.fittingSize
        hosting.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.appearance = appearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = hosting
        window.orderFront(nil)

        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        hosting.layoutSubtreeIfNeeded()

        let scale: CGFloat = 2.0
        let pixelW = max(1, Int(ceil(size.width * scale)))
        let pixelH = max(1, Int(ceil(size.height * scale)))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pixelW,
            pixelsHigh: pixelH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            XCTFail("Failed to allocate NSBitmapImageRep")
            return
        }
        rep.size = size
        hosting.cacheDisplay(in: hosting.bounds, to: rep)

        guard let png = rep.representation(using: .png, properties: [:]) else {
            XCTFail("Failed to encode PNG")
            return
        }
        try png.write(to: url)
        window.orderOut(nil)
    }

    private static func makeSampleThumbnail(size: NSSize, background: NSColor, accent: NSColor) -> NSImage {
        let img = NSImage(size: size)
        img.lockFocus()
        background.setFill()
        NSRect(origin: .zero, size: size).fill()
        accent.withAlphaComponent(0.85).setFill()
        NSRect(x: 6, y: 30, width: 24, height: 5).fill()
        accent.withAlphaComponent(0.45).setFill()
        NSRect(x: 6, y: 20, width: 34, height: 4).fill()
        NSRect(x: 6, y: 12, width: 28, height: 4).fill()
        img.unlockFocus()
        return img
    }
}
