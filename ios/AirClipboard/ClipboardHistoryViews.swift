import AirClipboardKit
import SwiftUI
import UIKit

enum HistoryFilter: String, CaseIterable, Identifiable {
    case all
    case starred
    case archived

    var id: String { rawValue }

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

    func matches(_ item: ClipboardHistoryItem) -> Bool {
        switch self {
        case .all: !item.isArchived
        case .starred: item.isStarred
        case .archived: item.isArchived
        }
    }
}

struct HistoryFilterBar: View {
    @Binding var selection: HistoryFilter
    let allCount: Int
    let starredCount: Int
    let archivedCount: Int
    var showCounts: Bool = false

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(HistoryFilter.allCases) { filter in
                    let isSelected = (selection == filter)
                    Button {
                        withAnimation(.snappy(duration: 0.2)) {
                            selection = filter
                        }
                    } label: {
                        HStack(spacing: 5) {
                            if let symbol = filter.symbolName {
                                Image(systemName: symbol)
                                    .font(.caption2.weight(.semibold))
                            }
                            Text(title(for: filter))
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(isSelected ? Color.white : Color.primary)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(
                            isSelected ? Color.accentColor : Color(.tertiarySystemGroupedBackground),
                            in: Capsule()
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func title(for filter: HistoryFilter) -> String {
        let base: String = switch filter {
        case .all: String(localized: "All")
        case .starred: String(localized: "Starred")
        case .archived: String(localized: "Archived")
        }
        guard showCounts else { return base }
        let count: Int = switch filter {
        case .all: allCount
        case .starred: starredCount
        case .archived: archivedCount
        }
        return "\(base) (\(count))"
    }
}

struct HistorySection: View {
    let targetName: String
    @Binding var isSelecting: Bool
    @Binding var selectedIDs: Set<UUID>
    @Binding var detailItemID: UUID?
    @Environment(AppModel.self) private var model
    @State private var filter: HistoryFilter = .all

    private var filteredItems: [ClipboardHistoryItem] {
        model.history.filter { filter.matches($0) }
    }

    private var previewItems: [ClipboardHistoryItem] {
        Array(filteredItems.prefix(6))
    }

    private var activeCount: Int {
        model.history.filter { !$0.isArchived }.count
    }

    var body: some View {
        Section {
            HistoryFilterBar(
                selection: $filter,
                allCount: activeCount,
                starredCount: model.history.filter(\.isStarred).count,
                archivedCount: model.history.filter(\.isArchived).count,
                showCounts: false
            )
            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)

            if previewItems.isEmpty {
                emptyRow
            } else {
                ForEach(previewItems) { item in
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
            }
        } header: {
            HStack {
                Text("History")
                Spacer()
                if !model.history.isEmpty {
                    NavigationLink {
                        ClipboardHistoryListView(targetName: targetName)
                    } label: {
                        HStack(spacing: 2) {
                            Text("View All (\(activeCount))")
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                        }
                        .font(.footnote.weight(.medium))
                        .textCase(nil)
                    }
                }
            }
        } footer: {
            if !previewItems.isEmpty {
                Text("Tap for Detail Sheet · Long-press any item to enter Selection Mode.")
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
    let targetName: String
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var filter: HistoryFilter = .all
    @State private var visibleCount = 20
    @State private var confirmingClear = false
    @State private var isSelecting = false
    @State private var selectedIDs = Set<UUID>()
    @State private var detailItemID: UUID?

    private static let pageSize = 20

    private var filteredItems: [ClipboardHistoryItem] {
        let base = model.history.filter { filter.matches($0) }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return base }
        return base.filter {
            $0.text.localizedCaseInsensitiveContains(trimmed)
                || ($0.filename?.localizedCaseInsensitiveContains(trimmed) ?? false)
                || ($0.deviceName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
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
                        Section {
                            HistoryFilterBar(
                                selection: $filter,
                                allCount: model.history.filter { !$0.isArchived }.count,
                                starredCount: model.history.filter(\.isStarred).count,
                                archivedCount: model.history.filter(\.isArchived).count,
                                showCounts: true
                            )
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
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
        .navigationTitle(isSelecting ? String(localized: "\(selectedIDs.count) Selected") : String(localized: "History"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(isSelecting)
        .searchable(text: $query, prompt: "Search text, links, or device…")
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
                    targetName: targetName,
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

// Row presentation and multi-select batch bar live in ClipboardHistoryRow.swift.
