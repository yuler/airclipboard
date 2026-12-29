import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PopoverView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var history: ClipboardHistoryStore
    @ObservedObject var updater: AppUpdater
    @ObservedObject var hotKey: HotKeyManager
    let onOpenSettings: () -> Void
    let onOpenHistory: () -> Void
    let onPreviewItem: (HistoryItem) -> Void

    @State private var showingNewGroup = false
    @State private var newGroupName = ""
    @State private var copiedItemId: UUID?
    @State private var copiedResetTask: Task<Void, Never>?
    @State private var broadcastingItemId: UUID?
    @State private var recentFeedbackMessage: String?
    @State private var recentFeedbackIsError = false
    @State private var feedbackResetTask: Task<Void, Never>?

    @State private var hoveringPause = false
    @State private var hoveringSettings = false
    @State private var hoveringBroadcast = false
    @State private var hoveringHistory = false
    @State private var hoveringQR = false
    @State private var hoveringGuest = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            header
            Divider()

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
        }
        .padding(14)
        .frame(width: 368)
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            guard model.attachment == .attached, model.status?.paired == true else { return false }
            Task { @MainActor in
                var urls: [URL] = []
                for p in providers {
                    if let data = await withCheckedContinuation({ cont in
                        p.loadDataRepresentation(forTypeIdentifier: UTType.fileURL.identifier) { data, _ in
                            cont.resume(returning: data)
                        }
                    }), let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL {
                        urls.append(url)
                    }
                }
                if !urls.isEmpty {
                    await model.broadcastDroppedFiles(urls)
                }
            }
            return true
        }
        .onDisappear {
            copiedResetTask?.cancel()
            copiedItemId = nil
            feedbackResetTask?.cancel()
            recentFeedbackMessage = nil
        }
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
    }

    private var header: some View {
        HStack(spacing: 6) {
            if model.attachment == .attached, let st = model.status, st.paired {
                groupSwitcherMenu(for: st)
                Text("· \(statusText(for: st))")
                    .font(.caption)
                    .foregroundStyle(statusColor(for: st))
                    .lineLimit(1)
            } else {
                Text("AirClipboard").font(.headline)
            }

            Spacer(minLength: 4)

            if model.attachment == .attached, let st = model.status, st.paired {
                Button {
                    model.togglePause()
                } label: {
                    Image(systemName: st.paused ? "play.fill" : "pause.fill")
                        .font(.caption)
                        .foregroundStyle(st.paused ? Color.accentColor : (hoveringPause ? .primary : .secondary))
                        .frame(width: 24, height: 24)
                        .background(
                            st.paused
                                ? Color.accentColor.opacity(0.16)
                                : (hoveringPause ? Color.primary.opacity(0.08) : Color.clear),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hoveringPause = $0 }
                .help(st.paused ? String(localized: "Resume Syncing") : String(localized: "Pause Syncing"))
            }

            Button {
                onOpenSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(.callout)
                    .foregroundStyle(hoveringSettings ? .primary : .secondary)
                    .frame(width: 24, height: 24)
                    .background(
                        hoveringSettings ? Color.primary.opacity(0.08) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringSettings = $0 }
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
            HStack(spacing: 6) {
                Circle()
                    .fill(statusDotColor(for: st))
                    .frame(width: 7, height: 7)
                Text(st.activeGroupName)
                    .font(.headline)
                    .lineLimit(1)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
    }

    private func statusDotColor(for st: DaemonStatus) -> Color {
        if st.hasDirectError { return .red }
        if st.paused { return .orange }
        if st.connected || st.isDirectReady { return .green }
        return .secondary
    }

    private func statusText(for st: DaemonStatus) -> String {
        if st.paused {
            return String(localized: "Paused")
        } else if st.hasDirectError {
            return String(localized: "Port Conflict")
        } else if st.isDirectReady && st.connected {
            return String(localized: "LAN + Relay")
        } else if st.isDirectReady {
            return String(localized: "LAN Ready")
        } else if st.connected {
            return String(localized: "Relay")
        } else {
            return String(localized: "Offline")
        }
    }

    private func statusColor(for st: DaemonStatus) -> Color {
        if st.hasDirectError { return .red }
        if st.paused { return .orange }
        return .secondary
    }

    private var broadcastTooltip: String {
        let base = String(localized: "Send current clipboard to \(model.status?.activeGroupName ?? "Group")")
        if hotKey.isBroadcastEnabled {
            return "\(base) (\(hotKey.broadcastShortcut.displayString))"
        }
        return base
    }

    private var historyTooltip: String {
        if hotKey.isEnabled {
            return String(localized: "Show Shared History (\(hotKey.shortcut.displayString))")
        }
        return String(localized: "Show Shared History")
    }

    private func flashCopied(_ id: UUID) {
        copiedResetTask?.cancel()
        copiedItemId = id
        copiedResetTask = Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled else { return }
            if copiedItemId == id {
                copiedItemId = nil
            }
        }
    }

    private func showRecentFeedback(_ message: String, isError: Bool) {
        feedbackResetTask?.cancel()
        recentFeedbackMessage = message
        recentFeedbackIsError = isError
        feedbackResetTask = Task {
            try? await Task.sleep(nanoseconds: isError ? 4_000_000_000 : 2_000_000_000)
            guard !Task.isCancelled else { return }
            if recentFeedbackMessage == message {
                recentFeedbackMessage = nil
            }
        }
    }

    private func broadcastRecentItem(_ item: HistoryItem) {
        guard broadcastingItemId == nil else { return }
        broadcastingItemId = item.id
        Task {
            let result = await model.broadcastHistoryItem(item, store: history)
            broadcastingItemId = nil
            switch result {
            case .success(let message):
                showRecentFeedback(message, isError: false)
            case .failure(let error):
                showRecentFeedback(error.localizedDescription, isError: true)
            }
        }
    }

    private func deleteRecentItem(_ item: HistoryItem) {
        if let remoteID = item.remoteID {
            history.removeMatchingLocalCopy(for: item)
            model.deleteRecent(id: remoteID)
        } else {
            history.delete(id: item.id)
        }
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

        broadcastRow

        if let errorText = model.broadcastError ?? (recentFeedbackIsError ? recentFeedbackMessage : nil) {
            HStack(spacing: 6) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.red)
                Text(errorText)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button {
                    model.broadcastError = nil
                    if recentFeedbackIsError { recentFeedbackMessage = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color.red.opacity(0.09), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(Color.red.opacity(0.28), lineWidth: 1))
        } else if let okText = recentFeedbackMessage, !recentFeedbackIsError {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.caption2)
                    .foregroundStyle(.green)
                Text(okText)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.green)
                    .lineLimit(1)
                Spacer(minLength: 4)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color.green.opacity(0.1), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
        }

        TimelineView(.periodic(from: .now, by: 1)) { context in
            VStack(alignment: .leading, spacing: 10) {
                ConnectedPeersStrip(peers: model.status?.connectedPeers ?? [], now: context.date)
                recentSection(now: context.date)
            }
        }

        sharedHistoryRow

        Divider()

        footerBar
    }

    private var broadcastRow: some View {
        let isAuto = model.status?.isAutoBroadcastEnabled ?? false
        return Button {
            model.broadcast()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "paperplane")
                    .font(.callout)
                    .foregroundStyle(Color.accentColor)
                Text(model.broadcastNotice ?? String(localized: "Broadcast Clipboard"))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(model.broadcastNotice != nil ? Color.accentColor : .primary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(isAuto ? String(localized: "Auto") : String(localized: "Manual"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(isAuto ? Color.accentColor : .secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                Color.primary.opacity(hoveringBroadcast ? 0.09 : 0.05),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringBroadcast = $0 }
        .help(broadcastTooltip)
    }

    private func recentSection(now: Date) -> some View {
        let topItems = Array(history.items.prefix(3))
        let isPaired = model.attachment == .attached && (model.status?.paired ?? false)
        let groupName = model.status?.activeGroupName ?? String(localized: "Group")
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("RECENT")
                    .font(.caption2.weight(.semibold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(history.items.count) items")
                    .font(.caption2)
                    .foregroundStyle(Color.accentColor)
            }

            if topItems.isEmpty {
                Text("No clipboard items yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                VStack(spacing: 2) {
                    ForEach(topItems) { item in
                        PopoverHistoryRow(
                            item: item,
                            now: now,
                            isCopied: copiedItemId == item.id,
                            isBroadcasting: broadcastingItemId == item.id,
                            isPaired: isPaired,
                            activeGroupName: groupName,
                            model: model,
                            history: history,
                            onPreview: onPreviewItem,
                            onBroadcast: broadcastRecentItem,
                            onCopied: flashCopied,
                            onDelete: deleteRecentItem
                        )
                    }
                }
            }
        }
    }

    private var sharedHistoryRow: some View {
        Button {
            onOpenHistory()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.callout)
                    .foregroundStyle(Color.accentColor)
                Text("Shared History")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                Spacer(minLength: 4)
                if hotKey.isEnabled {
                    Text(hotKey.shortcut.displayString)
                        .font(.caption2.monospaced())
                        .foregroundStyle(Color.accentColor.opacity(0.85))
                }
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(
                Color.accentColor.opacity(hoveringHistory ? 0.18 : 0.12),
                in: RoundedRectangle(cornerRadius: 8, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hoveringHistory = $0 }
        .help(historyTooltip)
    }

    private var footerBar: some View {
        let guestActive = !model.guests.isEmpty
        return HStack(spacing: 8) {
            Button {
                model.screen = .pair
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "qrcode")
                        .font(.caption)
                        .foregroundStyle(hoveringQR ? .primary : .secondary)
                    Text("Invite QR")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    hoveringQR ? Color.primary.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringQR = $0 }

            Button {
                model.screen = .guest
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "link")
                        .font(.caption)
                        .foregroundStyle(guestActive ? Color.accentColor : (hoveringGuest ? .primary : .secondary))
                    Text(guestActive ? String(localized: "Guest (Active)") : String(localized: "Guest"))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(guestActive ? Color.accentColor : .primary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(
                    guestActive
                        ? Color.accentColor.opacity(0.14)
                        : (hoveringGuest ? Color.primary.opacity(0.08) : Color.clear),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringGuest = $0 }

            Spacer()
        }
    }

    private func notice(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}
