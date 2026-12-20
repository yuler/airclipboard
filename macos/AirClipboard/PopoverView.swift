import AppKit
import SwiftUI

struct PopoverView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var history: ClipboardHistoryStore
    @ObservedObject var updater: AppUpdater
    @ObservedObject var hotKey: HotKeyManager
    let onOpenSettings: () -> Void
    let onOpenHistory: () -> Void

    @State private var confirmingClear = false
    @State private var showingNewGroup = false
    @State private var newGroupName = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if let v = updater.availableVersion {
                Button { updater.checkForUpdates() } label: {
                    Label("Update available: \(v)", systemImage: "arrow.down.circle")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
            }
            switch model.attachment {
            case .connecting:
                ProgressView().frame(maxWidth: .infinity)
            case .incompatible(let v):
                notice(String(localized: "A daemon (\(v)) with an incompatible API is running."))
                Button("Replace with bundled daemon") { Task { await model.replaceDaemon() } }
                    .buttonStyle(.borderedProminent)
            case .failed(let msg):
                notice(msg)
                Button("Start Daemon") { Task { await model.startOrRestartDaemon() } }
                    .buttonStyle(.borderedProminent)
            case .attached:
                if model.status?.paired == false {
                    UnpairedView(model: model)
                } else {
                    switch model.screen {
                    case .main:
                        content
                    case .pair:
                        PairView(model: model)
                    case .guest:
                        GuestView(model: model)
                    }
                }
            }
            Divider()
            historyHintBar
        }
        .padding(14)
        .frame(width: 380)
        .alert("New Device Group", isPresented: $showingNewGroup) {
            TextField("Group Name (e.g. Work)", text: $newGroupName)
            Button("Create") {
                let name = newGroupName
                newGroupName = ""
                Task { await model.createGroup(name: name) }
            }
            Button("Cancel", role: .cancel) { newGroupName = "" }
        } message: {
            Text("Creates an isolated group with its own encryption key and shared clipboard history.")
        }
        .confirmationDialog(
            "Clear Group History?",
            isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("Clear for All Devices", role: .destructive) {
                model.clearHistory()
            }
        } message: {
            Text("Removes all shared history from this Mac, other devices in the group, and the Relay queue.")
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if model.attachment == .attached, let st = model.status, st.paired {
                groupSwitcherMenu(for: st)
                statusBadge(for: st)
            } else {
                Text("AirClipboard").font(.headline)
            }
            Spacer()
            Button {
                onOpenHistory()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
            }
            .buttonStyle(.plain)
            .help(historyTooltip)
            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.plain)
            .keyboardShortcut(",", modifiers: .command)
            .help(String(localized: "Settings… (⌘,)"))
        }
    }

    private func groupSwitcherMenu(for st: DaemonStatus) -> some View {
        Menu {
            ForEach(st.allGroups) { grp in
                Button {
                    model.switchGroup(id: grp.id)
                } label: {
                    if grp.active {
                        Label(grp.name, systemImage: "checkmark")
                    } else {
                        Text(grp.name)
                    }
                }
            }
            if !st.allGroups.isEmpty {
                Divider()
            }
            Button {
                showingNewGroup = true
            } label: {
                Label("New Group…", systemImage: "plus")
            }
            Button {
                model.screen = .pair
            } label: {
                Label("Invite / Join Group (QR)…", systemImage: "qrcode")
            }
        } label: {
            HStack(spacing: 5) {
                Circle()
                    .fill(st.connected || st.isDirectReady ? Color.green : Color.secondary)
                    .frame(width: 7, height: 7)
                Text(st.activeGroupName)
                    .font(.headline)
                    .lineLimit(1)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private var historyTooltip: String {
        if hotKey.isEnabled {
            return String(localized: "Show Shared History (\(hotKey.shortcut.displayString))")
        }
        return String(localized: "Show Shared History")
    }

    private var historyHintBar: some View {
        Button {
            onOpenHistory()
        } label: {
            HStack {
                Label("Floating History Panel", systemImage: "magnifyingglass")
                    .font(.caption)
                Spacer()
                if hotKey.isEnabled {
                    Text(hotKey.shortcut.displayString)
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 4))
                }
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func statusBadge(for st: DaemonStatus) -> some View {
        if st.paused {
            badge(String(localized: "Paused"), color: .orange)
        } else if st.hasDirectError {
            badge(String(localized: "Port Conflict"), color: .red)
        } else if st.isDirectReady && st.connected {
            badge(String(localized: "LAN + Relay"), color: .green)
        } else if st.isDirectReady {
            badge(String(localized: "LAN"), color: .green)
        } else if st.connected {
            badge(String(localized: "Relay"), color: .green)
        } else {
            badge(String(localized: "Offline"), color: .gray)
        }
    }

    private func badge(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.caption2.bold())
            .padding(.horizontal, 7).padding(.vertical, 2)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color == .gray ? .secondary : color)
    }

    @ViewBuilder private var content: some View {
        if let st = model.status, let err = st.directError, !err.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                        .font(.caption)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Direct Port Unavailable")
                            .font(.caption.bold())
                            .foregroundStyle(.red)
                        Text(err)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button("Change Port in Settings…") {
                    onOpenSettings()
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.red)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.red.opacity(0.35), lineWidth: 1))
        }

        if let warning = model.latestSkipWarning {
            SkipWarningCard(warning: warning) {
                model.dismissSkipWarning()
            }
        }

        Button {
            model.broadcast()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "arrow.up.right.circle.fill")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Broadcast Clipboard")
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(model.broadcastNotice ?? String(localized: "Send current clipboard to \(model.status?.activeGroupName ?? "Group")"))
                        .font(.caption2)
                        .foregroundStyle(model.broadcastNotice != nil ? .green : .secondary)
                        .lineLimit(1)
                }
                Spacer()
                if hotKey.isBroadcastEnabled {
                    Text(hotKey.broadcastShortcut.displayString)
                        .font(.caption2.monospaced())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
                        .foregroundStyle(.primary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor.opacity(0.28), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)

        // Connected device pills live in Views/ConnectedPeersStrip.swift.
        ConnectedPeersStrip(peers: model.status?.connectedPeers ?? [])

        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Shared History")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                if !model.recent.isEmpty {
                    Button("Clear All") {
                        confirmingClear = true
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.red)
                }
            }

            if model.recent.isEmpty {
                VStack(spacing: 4) {
                    Text("No shared items yet")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text("Copy text and press \(hotKey.broadcastShortcut.displayString) to broadcast to this group.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 8))
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(model.recent) { item in
                            historyRow(item)
                        }
                    }
                }
                .frame(minHeight: 220, maxHeight: 360)
            }
        }

        HStack(spacing: 10) {
            Button {
                model.screen = .pair
            } label: {
                Label("Invite QR", systemImage: "qrcode")
                    .font(.callout.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
            Button {
                model.screen = .guest
            } label: {
                Label(model.guests.isEmpty ? "Guest" : "Guest (Active)", systemImage: "link")
                    .font(.callout.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 4)
            }
            .buttonStyle(.bordered)
        }
        .controlSize(.large)
    }

    private func historyRow(_ item: RecentPayload) -> some View {
        HStack(spacing: 8) {
            Button {
                if item.isFile, let path = item.savedPath, FileManager.default.fileExists(atPath: path) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                } else {
                    model.write(item)
                }
            } label: {
                HStack(spacing: 8) {
                    popoverRowLeading(item)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(popoverRowTitle(item))
                            .font(item.isImage || item.isFile
                                  ? .system(.callout, weight: .medium)
                                  : .system(.callout, design: .monospaced))
                            .lineLimit(1)
                            .truncationMode(item.isFile ? .middle : .tail)
                            .foregroundStyle(.primary)
                        HStack(spacing: 5) {
                            Text(item.sender.isEmpty ? String(localized: "Device") : item.sender)
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(
                                    (item.direction == "sent" ? Color.secondary : Color.accentColor).opacity(0.16),
                                    in: Capsule()
                                )
                                .foregroundStyle(item.direction == "sent" ? Color.secondary : Color.accentColor)
                            Text("·")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                            Text(Date(timeIntervalSince1970: TimeInterval(item.ts)), style: .relative)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                model.deleteRecent(id: item.id)
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(5)
                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
            }
            .buttonStyle(.plain)
            .help(String(localized: "Delete from all devices in group"))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(.quaternary.opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        .contextMenu {
            Button("Copy") { model.write(item) }
            if item.isImage || item.isFile {
                Button("Save to Downloads") {
                    Task {
                        await model.saveImageToDownloads(
                            id: item.id,
                            filename: item.filename,
                            mime: item.mime,
                            savedPath: item.savedPath
                        )
                    }
                }
                Button("Save As…") {
                    Task {
                        await model.saveImageWithPanel(
                            id: item.id,
                            filename: item.filename,
                            mime: item.mime,
                            savedPath: item.savedPath
                        )
                    }
                }
            }
            Divider()
            Button("Delete from Group", role: .destructive) {
                model.deleteRecent(id: item.id)
            }
        }
    }

    @ViewBuilder
    private func popoverRowLeading(_ item: RecentPayload) -> some View {
        if item.isImage {
            if let thumb = history.thumbnail(for: item.id) {
                Image(nsImage: thumb)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 34, height: 34)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
                    )
            } else {
                Image(systemName: "photo")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(width: 34, height: 34)
                    .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .onAppear {
                        model.loadThumbnailIfNeeded(id: item.id, savedPath: item.savedPath)
                    }
            }
        } else if item.isFile {
            Image(systemName: "doc.fill")
                .font(.callout)
                .foregroundStyle(Color.accentColor)
                .frame(width: 34, height: 34)
                .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func popoverRowTitle(_ item: RecentPayload) -> String {
        if item.isImage {
            return MediaFormatters.imageSummary(
                mime: item.mime,
                width: item.width,
                height: item.height,
                byteSize: item.byteSize
            )
        }
        if item.isFile {
            return (item.filename?.isEmpty == false) ? item.filename! : String(localized: "File")
        }
        let text = item.effectiveText.isEmpty ? item.text : item.effectiveText
        return text.replacingOccurrences(of: "\n", with: " ")
    }

    private func notice(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
