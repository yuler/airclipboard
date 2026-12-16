import AirClipboardKit
import SwiftUI

struct HomeView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model
    @State private var scanning = false
    @State private var pendingBroadcast: PendingBroadcast?
    @State private var showingShortcutsGuide = false
    @State private var showingAllowPaste = false
    @State private var isSelecting = false
    @State private var selectedIDs = Set<UUID>()
    @State private var detailItemID: UUID?

    private var detailItem: ClipboardHistoryItem? {
        guard let detailItemID else { return nil }
        return model.history.first { $0.id == detailItemID }
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                List {
                    if let toast = model.liveToast {
                        Section {
                            liveToastBanner(toast)
                                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                                .listRowBackground(Color.clear)
                        }
                    }

                    Section {
                        liveBroadcastCard
                            .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                            .listRowBackground(Color.clear)
                    } footer: {
                        if let result = model.lastResult {
                            Text(result)
                        }
                    }

                    HistorySection(
                        targetName: pairing.displayName,
                        isSelecting: $isSelecting,
                        selectedIDs: $selectedIDs,
                        detailItemID: $detailItemID
                    )

                    if !model.shortcutsCardDismissed {
                        Section {
                            shortcutsCompactCard
                                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                                .listRowBackground(Color.clear)
                        }
                    }
                }
                .listSectionSpacing(.compact)
                .safeAreaInset(edge: .bottom) {
                    if isSelecting {
                        Color.clear.frame(height: 68)
                    }
                }

                if isSelecting {
                    HistorySelectionBatchBar(
                        selectedCount: selectedIDs.count,
                        onStar: {
                            model.setStarred(ids: selectedIDs, starred: true)
                            exitSelectionMode()
                        },
                        onArchive: {
                            model.setArchived(ids: selectedIDs, archived: true)
                            exitSelectionMode()
                        },
                        onDelete: {
                            model.deleteHistoryItems(ids: selectedIDs)
                            exitSelectionMode()
                        }
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle(isSelecting ? String(localized: "\(selectedIDs.count) Selected") : String(localized: "AirClipboard"))
            .navigationBarTitleDisplayMode(.inline)
            .refreshable {
                model.refreshClipboardPreview()
                async let syncTask: Void = model.syncHistory()
                async let probeTask: Void = model.probe()
                _ = await (syncTask, probeTask)
            }
            .toolbar {
                if isSelecting {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") { exitSelectionMode() }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        let activeIDs = Set(model.history.filter { !$0.isArchived }.map(\.id))
                        let allSelected = !activeIDs.isEmpty && selectedIDs.isSuperset(of: activeIDs)
                        Button(allSelected ? "Deselect All" : "Select All") {
                            if allSelected {
                                selectedIDs.removeAll()
                            } else {
                                selectedIDs = activeIDs
                            }
                        }
                        .fontWeight(.semibold)
                    }
                } else {
                    ToolbarItem(placement: .topBarLeading) {
                        deviceSwitcherMenu
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        NavigationLink {
                            SettingsView(pairing: pairing)
                        } label: {
                            Image(systemName: "gearshape")
                        }
                        .accessibilityLabel("Settings")
                    }
                }
            }
            .sheet(isPresented: $scanning) {
                ScannerSheet { raw in
                    scanning = false
                    model.submitPairing(raw)
                }
            }
            .sheet(item: $pendingBroadcast) { draft in
                BroadcastConfirmSheet(
                    text: draft.text,
                    targetName: pairing.displayName,
                    routeSummary: model.bestRouteSummary,
                    isBusy: model.busy,
                    onConfirm: {
                        let text = draft.text
                        pendingBroadcast = nil
                        Task { @MainActor in await model.push(text) }
                    },
                    onCancel: {
                        pendingBroadcast = nil
                    }
                )
            }
            .sheet(isPresented: $showingShortcutsGuide) {
                ShortcutsGuideSheet()
            }
            .sheet(isPresented: $showingAllowPaste) {
                AllowPasteSetupSheet()
            }
            .sheet(isPresented: Binding(
                get: { detailItem != nil },
                set: { if !$0 { detailItemID = nil } }
            )) {
                if let item = detailItem {
                    ClipboardHistoryDetailSheet(
                        item: item,
                        targetName: pairing.displayName,
                        routeSummary: model.bestRouteSummary,
                        isBusy: model.busy,
                        onCopy: { model.copyHistoryItem(item) },
                        onSend: { Task { await model.pushHistoryItem(item) } },
                        onToggleStar: { model.toggleStar(id: item.id) },
                        onToggleArchive: { model.toggleArchive(id: item.id) },
                        onDelete: { model.deleteHistoryItem(id: item.id) }
                    )
                }
            }
        }
    }

    // MARK: Live Toast

    private func liveToastBanner(_ toast: LiveToast) -> some View {
        HStack(spacing: 8) {
            Image(systemName: toast.isIncoming ? "arrow.down.circle.fill" : "checkmark.circle.fill")
                .font(.subheadline)
                .foregroundStyle(toast.isIncoming ? Color.green : Color.accentColor)
            Text(toast.message)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(
            (toast.isIncoming ? Color.green : Color.accentColor).opacity(0.12),
            in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous)
        )
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: Live Broadcast Card

    @ViewBuilder
    private var liveBroadcastCard: some View {
        if model.canAutoReadClipboard {
            autoReadBroadcastCard
        } else {
            pasteGuardBroadcastCard
        }
    }

    private var autoReadBroadcastCard: some View {
        let snapshot = model.clipboardSnapshot
        let text = snapshot?.trimmedText ?? ""
        let canSend = !text.isEmpty && !(snapshot?.isOversized ?? false) && !model.busy

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("NEW · From Clipboard", systemImage: "bolt.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.12), in: Capsule())

                Spacer()

                if let snapshot, !snapshot.isEmpty {
                    Text("\(snapshot.kindLabel) · \(snapshot.charCount) chars")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(snapshot.isOversized ? .red : .secondary)
                } else {
                    Text("Empty")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            if let snapshot, !snapshot.trimmedText.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text(snapshot.trimmedText)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    if snapshot.isOversized {
                        Text("Exceeds 64 KiB broadcast limit.")
                            .font(.caption2)
                            .foregroundStyle(.red)
                    } else {
                        Text("Auto-read on open · Ready to send to \(pairing.displayName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } else if snapshot?.hasImage == true {
                Text("Image detected in clipboard. Plain text broadcasts directly.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Copy text on this iPhone to preview and broadcast in one tap.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                Button {
                    model.refreshClipboardPreview()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)

                Spacer()

                Button {
                    guard !text.isEmpty else {
                        model.reportEmptyClipboard()
                        return
                    }
                    Task { await model.push(text) }
                } label: {
                    Label("Broadcast", systemImage: "paperplane.fill")
                        .font(.subheadline.weight(.semibold))
                }
                .airGlassProminentButton()
                .controlSize(.small)
                .disabled(!canSend)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    private var pasteGuardBroadcastCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Paste Prompt Guard", systemImage: "doc.on.clipboard")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.orange.opacity(0.14), in: Capsule())

                Spacer()

                Button {
                    showingAllowPaste = true
                } label: {
                    HStack(spacing: 2) {
                        Text("Configure")
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.semibold))
                }
                .buttonStyle(.borderless)
            }

            Text("Allow Paste is not verified yet. Tap Paste below to read your clipboard without system prompts.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                if let route = model.bestRouteSummary {
                    Label("E2EE · \(route)", systemImage: "lock.shield")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                PasteButton(payloadType: String.self) { strings in
                    let text = strings.first ?? ""
                    Task { @MainActor in
                        if text.isEmpty {
                            model.reportEmptyClipboard()
                        } else {
                            pendingBroadcast = PendingBroadcast(text: text)
                        }
                    }
                }
                .buttonBorderShape(.capsule)
                .disabled(model.busy)
            }
        }
        .padding(14)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    // MARK: Shortcuts Compact Card

    private var shortcutsCompactCard: some View {
        HStack(spacing: 12) {
            Button {
                showingShortcutsGuide = true
            } label: {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(Color.indigo.opacity(0.14))
                            .frame(width: 34, height: 34)
                        Image(systemName: "bolt.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.indigo)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Shortcuts Quick Triggers")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("Control Center · Action Button · Back Tap")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.snappy(duration: 0.2)) {
                    model.dismissShortcutsCard()
                }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Dismiss Shortcuts Card")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: AirDesign.cardRadius, style: .continuous))
    }

    // MARK: Device Switcher Menu

    private var deviceSwitcherMenu: some View {
        Menu {
            ForEach(model.pairings) { item in
                let isActive = (item.id == pairing.id)
                Button {
                    model.switchTo(id: item.id)
                } label: {
                    if isActive {
                        let subtitle = model.bestRouteSummary ?? (model.probing ? String(localized: "Checking routes…") : String(localized: "Offline"))
                        Label("\(item.displayName) — \(subtitle)", systemImage: "checkmark")
                    } else {
                        Text("\(item.displayName) — \(item.primaryAddress)")
                    }
                }
            }

            Divider()

            Button {
                scanning = true
            } label: {
                Label("Scan New Device", systemImage: "qrcode.viewfinder")
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "arrow.left.arrow.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Circle()
                    .fill(statusDotColor)
                    .frame(width: 8, height: 8)
                Text(pairing.displayName)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
            }
        }
        .accessibilityLabel("Switch Paired Device")
    }

    private var statusDotColor: Color {
        if model.hasReachableRoute || model.isLiveWSConnected { return .green }
        if model.probing { return .orange }
        return .secondary
    }

    private func exitSelectionMode() {
        withAnimation(.snappy(duration: 0.2)) {
            isSelecting = false
            selectedIDs.removeAll()
        }
    }
}
