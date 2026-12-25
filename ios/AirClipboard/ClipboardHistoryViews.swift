import AirClipboardKit
import SwiftUI
import UIKit

private extension HistoryFilter {
    var label: LocalizedStringKey {
        switch self {
        case .all: "All"
        case .starred: "Starred"
        case .archived: "Archived"
        }
    }

    var symbolName: String? {
        switch self {
        case .all: nil
        case .starred: "star.fill"
        case .archived: "archivebox"
        }
    }
}

struct HistoryFilterBar: View {
    @Binding var selection: HistoryFilter

    var body: some View {
        HStack(spacing: 2) {
            ForEach(HistoryFilter.allCases) { option in
                Button { selection = option } label: {
                    HStack(spacing: 4) {
                        if let symbol = option.symbolName { Image(systemName: symbol) }
                        Text(option.label)
                    }
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .contentShape(Capsule())
                    .background {
                        if selection == option {
                            Capsule().fill(.clear).airGlassSurface(in: Capsule())
                        }
                    }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }
        .padding(3)
        .background(Color(.tertiarySystemFill), in: Capsule())
        .listRowInsets(EdgeInsets())
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

struct HistorySection: View {
    @Binding var filter: HistoryFilter
    let query: String
    @Binding var isSelecting: Bool
    @Binding var selectedIDs: Set<UUID>
    @Binding var detailItemID: UUID?
    @Binding var activeBatchID: String?
    @Environment(AppModel.self) private var model

    private var filteredItems: [ClipboardHistoryItem] {
        filter.results(in: model.history, query: query)
    }

    private var displayEntries: [HistoryDisplayEntry] {
        let grouped = HistoryDisplayEntry.group(filteredItems)
        return query.isEmpty && !isSelecting ? Array(grouped.prefix(6)) : grouped
    }

    var body: some View {
        if !isSelecting {
            Section {
                HistoryFilterBar(selection: $filter)
            } header: {
                HStack {
                    Text("History").font(.title3.bold()).foregroundStyle(Color(uiColor: .label)).textCase(nil)
                    Spacer()
                    if !model.history.isEmpty {
                        NavigationLink {
                            ClipboardHistoryListView(query: query, filter: filter)
                        } label: {
                            HStack(spacing: 2) {
                                Text("View All")
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                            }
                            .font(.footnote.weight(.medium))
                            .textCase(nil)
                        }
                    }
                }
            }
        }
        Section {
            if displayEntries.isEmpty && !query.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if displayEntries.isEmpty {
                emptyRow
            } else {
                ForEach(displayEntries) { entry in
                    switch entry {
                    case .batch(let batchID, let batchItems) where !isSelecting:
                        BatchHistoryRow(
                            batchID: batchID,
                            items: batchItems,
                            onTap: { activeBatchID = batchID },
                            onSaveAll: { Task { _ = await model.saveBatchMediaToPhotos(batchItems) } }
                        )
                    case .batch(_, let batchItems):
                        ForEach(batchItems) { item in
                            ClipboardHistoryRow(
                                item: item,
                                showTextBadge: false,
                                isHighlighted: model.highlightedItemID == item.id,
                                isSelecting: isSelecting,
                                isSelected: selectedIDs.contains(item.id),
                                busy: model.busy,
                                onTap: { toggleSelection(item.id) },
                                onLongPress: { enterSelectionMode(with: item.id) },
                                onSend: { Task { await model.pushHistoryItem(item) } },
                                onToggleStar: { model.toggleStar(id: item.id) },
                                onToggleArchive: { model.toggleArchive(id: item.id) },
                                onDelete: { model.deleteHistoryItem(id: item.id) }
                            )
                        }
                    case .single(let item):
                        ClipboardHistoryRow(
                            item: item,
                            showTextBadge: !isSelecting,
                            isHighlighted: model.highlightedItemID == item.id,
                            isSelecting: isSelecting,
                            isSelected: selectedIDs.contains(item.id),
                            busy: model.busy,
                            onTap: {
                                if isSelecting {
                                    toggleSelection(item.id)
                                } else {
                                    detailItemID = item.id
                                }
                            },
                            onLongPress: {
                                enterSelectionMode(with: item.id)
                            },
                            onSend: { Task { await model.pushHistoryItem(item) } },
                            onToggleStar: { model.toggleStar(id: item.id) },
                            onToggleArchive: { model.toggleArchive(id: item.id) },
                            onDelete: { model.deleteHistoryItem(id: item.id) }
                        )
                    }
                }
            }
        }
    }

    private var emptyRow: some View {
        let message: LocalizedStringKey = switch filter {
        case .all: "Copied, pushed, and pulled text appears here."
        case .starred: "No starred items yet. Swipe right on any item to star it."
        case .archived: "No archived items. Swipe left on any item to archive it."
        }
        return Text(message)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
    }

    private func enterSelectionMode(with id: UUID) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.snappy(duration: 0.2)) {
            isSelecting = true
            selectedIDs.insert(id)
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }
}

struct ClipboardHistoryListView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var filter: HistoryFilter = .all
    @State private var visibleCount = 20
    @State private var confirmingClear = false
    @State private var isSelecting = false
    @State private var selectedIDs = Set<UUID>()
    @State private var detailItemID: UUID?

    private static let pageSize = 20

    init(query: String, filter: HistoryFilter) {
        _query = State(initialValue: query)
        _filter = State(initialValue: filter)
    }

    private var filteredItems: [ClipboardHistoryItem] {
        filter.results(in: model.history, query: query)
    }

    private var pagedItems: [ClipboardHistoryItem] {
        Array(filteredItems.prefix(visibleCount))
    }

    private var hasMorePages: Bool {
        pagedItems.count < filteredItems.count
    }

    private var detailItem: ClipboardHistoryItem? {
        guard let detailItemID else { return nil }
        return model.history.first { $0.id == detailItemID }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                if model.history.isEmpty {
                    ContentUnavailableView(
                        "No Clipboard History",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("Copied, pushed, and pulled text appears here.")
                    )
                } else {
                    List {
                        if !isSelecting {
                            Section { HistoryFilterBar(selection: $filter) }
                        }

                        if filteredItems.isEmpty {
                            Section {
                                if !query.isEmpty {
                                    ContentUnavailableView.search(text: query)
                                        .listRowBackground(Color.clear)
                                } else {
                                    Text(filter == .starred ? "No starred items yet." : "No archived items.")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        } else {
                            Section {
                                ForEach(pagedItems) { item in
                                    ClipboardHistoryRow(
                                        item: item,
                                        isHighlighted: model.highlightedItemID == item.id,
                                        isSelecting: isSelecting,
                                        isSelected: selectedIDs.contains(item.id),
                                        busy: model.busy,
                                        onTap: {
                                            if isSelecting {
                                                toggleSelection(item.id)
                                            } else {
                                                detailItemID = item.id
                                            }
                                        },
                                        onLongPress: {
                                            enterSelectionMode(with: item.id)
                                        },
                                        onSend: { Task { await model.pushHistoryItem(item) } },
                                        onToggleStar: { model.toggleStar(id: item.id) },
                                        onToggleArchive: { model.toggleArchive(id: item.id) },
                                        onDelete: { model.deleteHistoryItem(id: item.id) }
                                    )
                                }

                                if hasMorePages {
                                    HStack(spacing: 8) {
                                        Spacer()
                                        ProgressView()
                                            .controlSize(.small)
                                        Text("Loading more · \(pagedItems.count) / \(filteredItems.count)")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                    }
                                    .padding(.vertical, 8)
                                    .onAppear {
                                        visibleCount = min(filteredItems.count, visibleCount + Self.pageSize)
                                    }
                                }
                            } footer: {
                                Text("Archived items stay hidden from the main feed until you switch to Archived.")
                            }
                        }
                    }
                    .safeAreaInset(edge: .bottom) {
                        if isSelecting {
                            Color.clear.frame(height: 68)
                        }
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
        .navigationTitle(isSelecting ? AppLanguage.text("\(selectedIDs.count) Selected") : AppLanguage.text("History"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .safeAreaInset(edge: .bottom) {
            if !isSelecting { HistorySearchBar(query: $query) }
        }
        .onChange(of: filter) { _, _ in visibleCount = Self.pageSize }
        .onChange(of: query) { _, _ in visibleCount = Self.pageSize }
        .toolbar {
            if isSelecting {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Cancel") { exitSelectionMode() }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    let allVisibleIDs = Set(filteredItems.map(\.id))
                    let allSelected = !allVisibleIDs.isEmpty && selectedIDs.isSuperset(of: allVisibleIDs)
                    Button(allSelected ? "Deselect All" : "Select All") {
                        if allSelected {
                            selectedIDs.removeAll()
                        } else {
                            selectedIDs = allVisibleIDs
                        }
                    }
                    .fontWeight(.semibold)
                }
            } else if !model.history.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(role: .destructive) {
                        confirmingClear = true
                    } label: {
                        Image(systemName: "trash")
                    }
                    .accessibilityLabel("Clear All")
                }
            }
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
        .confirmationDialog(
            "Clear Clipboard History?",
            isPresented: $confirmingClear,
            titleVisibility: .visible
        ) {
            Button("Clear for All Devices", role: .destructive) { model.clearHistory() }
        } message: {
            Text("Removes all shared history from this iPhone, other devices in the group, and the Relay queue.")
        }
    }

    private func enterSelectionMode(with id: UUID) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        withAnimation(.snappy(duration: 0.2)) {
            isSelecting = true
            selectedIDs.insert(id)
        }
    }

    private func exitSelectionMode() {
        withAnimation(.snappy(duration: 0.2)) {
            isSelecting = false
            selectedIDs.removeAll()
        }
    }

    private func toggleSelection(_ id: UUID) {
        if selectedIDs.contains(id) {
            selectedIDs.remove(id)
        } else {
            selectedIDs.insert(id)
        }
    }
}

// Rows and bottom controls live in ClipboardHistoryRow.swift and HistoryTools.swift.
