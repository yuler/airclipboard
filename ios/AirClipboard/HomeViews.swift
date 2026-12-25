import AirClipboardKit
import SwiftUI

struct HomeView: View {
    let pairing: Pairing
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var filter = HistoryFilter.all
    @State private var scanning = false
    @State private var pendingBroadcast: PendingBroadcast?
    @State private var pendingBatch: PendingBatchBroadcast?
    @State private var activeBatchID: String?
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

                    if query.isEmpty && !isSelecting {
                        Section {
                            LiveBroadcastCardView(
                                pendingBroadcast: $pendingBroadcast,
                                pendingBatch: $pendingBatch,
                                showingAllowPaste: $showingAllowPaste
                            )
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                        }
                    }
                    HistorySection(
                        filter: $filter,
                        query: query,
                        isSelecting: $isSelecting,
                        selectedIDs: $selectedIDs,
                        detailItemID: $detailItemID,
                        activeBatchID: $activeBatchID
                    )
                }
                .listSectionSpacing(12)
                .contentMargins(.top, 16, for: .scrollContent)
                .safeAreaInset(edge: .bottom) {
                    if isSelecting {
                        Color.clear.frame(height: 68)
                    } else {
                        HistorySearchBar(query: $query, showsShortcuts: true) {
                            showingShortcutsGuide = true
                        }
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
                            model.setArchived(ids: selectedIDs, archived: filter != .archived)
                            exitSelectionMode()
                        },
                        onDelete: {
                            model.deleteHistoryItems(ids: selectedIDs)
                            exitSelectionMode()
                        },
                        isArchiveFilter: filter == .archived
                    )
                    .padding(.horizontal, 16)
                    .padding(.bottom, 12)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .navigationTitle(isSelecting ? AppLanguage.text("\(selectedIDs.count) Selected") : AppLanguage.text("AirClipboard"))
            .navigationBarTitleDisplayMode(.inline)
            .onChange(of: pairing.id) {
                query = ""
                filter = .all
                detailItemID = nil
                exitSelectionMode()
            }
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
                        let activeIDs = Set(filter.results(in: model.history, query: query).map(\.id))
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
            .sheet(item: $pendingBatch) { _ in
                BatchBroadcastConfirmSheet(
                    draft: $pendingBatch,
                    targetName: pairing.displayName,
                    isBusy: model.busy || model.largeUpload != nil || model.batchUpload != nil,
                    onConfirm: { batch in
                        pendingBatch = nil
                        model.pushBatch(batch)
                    },
                    onCancel: {
                        pendingBatch?.cleanupAllTempFiles()
                        pendingBatch = nil
                    }
                )
            }
            .sheet(isPresented: Binding(get: { activeBatchID != nil }, set: { if !$0 { activeBatchID = nil } })) {
                if let bid = activeBatchID {
                    BatchHistoryDetailSheet(batchID: bid) { itemID in
                        detailItemID = itemID
                    }
                }
            }
            .sheet(item: $pendingBroadcast) { draft in
                BroadcastConfirmSheet(
                    draft: draft,
                    targetName: pairing.displayName,
                    isBusy: model.busy || model.largeUpload != nil,
                    onConfirm: {
                        let content = draft.content
                        pendingBroadcast = nil
                        Task { @MainActor in
                            switch content {
                            case .text(let text):
                                await model.push(text)
                            case .image(let data, let mime, let filename, let w, let h):
                                await model.pushImage(data, mime: mime, filename: filename, width: w, height: h)
                            case .file(let data, let mime, let filename):
                                await model.pushFile(data, mime: mime, filename: filename)
                            case .largeFile(let url, let mime, let filename, _, let duration, let w, let h, let thumbData):
                                model.pushLargeFile(
                                    fileURL: url,
                                    mime: mime,
                                    filename: filename,
                                    duration: duration,
                                    width: w,
                                    height: h,
                                    thumbnailBase64: thumbData?.base64EncodedString(),
                                    removeTempOnFinish: true
                                )
                            }
                        }
                    },
                    onCancel: {
                        if case .largeFile(let url, _, _, _, _, _, _, _) = draft.content {
                            try? FileManager.default.removeItem(at: url)
                        }
                        pendingBroadcast = nil
                    }
                )
            }
            .sheet(isPresented: $showingShortcutsGuide) {
                ShortcutsGuideSheet()
            }
            .sheet(isPresented: $showingAllowPaste) {
                ShortcutsGuideSheet(pasteOnly: true)
            }
            .sheet(isPresented: Binding(
                get: { detailItem != nil },
                set: { if !$0 { detailItemID = nil } }
            )) {
                if let item = detailItem {
                    ClipboardHistoryDetailSheet(
                        item: item,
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

    // Live Broadcast Card lives in BroadcastCardView.swift.

    // MARK: Device Switcher Menu

    private var deviceSwitcherMenu: some View {
        Menu {
            ForEach(model.pairings) { item in
                let isActive = (item.id == pairing.id)
                Button {
                    model.switchTo(id: item.id)
                } label: {
                    if isActive {
                        let subtitle = model.bestRouteSummary ?? (model.probing ? AppLanguage.text("Checking routes…") : AppLanguage.text("Offline"))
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
