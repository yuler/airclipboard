import SwiftUI

struct HistoryPanelView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var state: HistoryPanelState
    @ObservedObject var model: AppModel
    let onSelect: (HistoryItem) -> Void
    let onBroadcast: (HistoryItem) -> Void
    let onCopyOnly: (HistoryItem) -> Void
    let onPasteAndKeepOpen: (HistoryItem) -> Void
    let onDownloadLAN: (HistoryItem) -> Void
    let onPreview: (HistoryItem) -> Void
    let onRevealInFinder: (HistoryItem) -> Void
    let onSave: (HistoryItem) -> Void
    let onSaveAs: (HistoryItem) -> Void
    let onDelete: (HistoryItem) -> Void
    let onSwitchGroup: (String) -> Void
    let onClose: () -> Void

    @FocusState private var searchFocused: Bool
    @State private var hoveredID: UUID?

    private var filtered: [HistoryItem] {
        store.filteredItems(matching: state.query, filter: state.filter)
    }

    private var sections: [HistoryDateSection] {
        HistoryDateSection.group(filtered)
    }

    private var selectedItem: HistoryItem? {
        guard filtered.indices.contains(state.selectedIndex) else { return nil }
        return filtered[state.selectedIndex]
    }

    private var isPaired: Bool {
        model.attachment == .attached && (model.status?.paired ?? false)
    }

    private var activeGroupName: String {
        model.status?.activeGroupName ?? String(localized: "Group")
    }

    private var allGroups: [GroupSummary] {
        model.status?.allGroups ?? []
    }

    private var currentActions: [HistoryActionItem] {
        guard let selectedItem else { return [] }
        return HistoryActionCatalog.actions(
            for: selectedItem,
            targetAppName: state.previousAppName,
            autoPasteEnabled: store.autoPasteEnabled,
            isPaired: isPaired,
            activeGroupName: activeGroupName
        )
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            VStack(spacing: 0) {
                searchBar
                Divider()
                filterBar
                Divider()
                HStack(spacing: 0) {
                    itemList
                        .frame(width: 300)
                    Divider()
                    HistoryPreviewPane(
                        store: store,
                        model: model,
                        item: selectedItem,
                        activeGroupName: activeGroupName,
                        isBroadcasting: selectedItem != nil && state.broadcastingItemID == selectedItem?.id,
                        onPreview: onPreview
                    )
                }
                Divider()
                // Footer capsule & toast bar live in HistoryPanelFooterBar.swift.
                HistoryPanelFooterBar(
                    state: state,
                    selectedItem: selectedItem,
                    autoPasteEnabled: store.autoPasteEnabled,
                    onPrimaryAction: { item in
                        if item.needsLANDownload {
                            onDownloadLAN(item)
                        } else {
                            onSelect(item)
                        }
                    },
                    onToggleActionsMenu: {
                        if state.isActionsMenuOpen {
                            closeActionsMenu()
                        } else {
                            state.actionsQuery = ""
                            state.selectedActionIndex = 0
                            state.isActionsMenuOpen = true
                        }
                    }
                )
            }

            if state.isActionsMenuOpen, let selectedItem {
                Color.black.opacity(0.001)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        closeActionsMenu()
                    }

                HistoryActionsMenuView(
                    itemTitle: selectedItem.summaryTitle,
                    actions: currentActions,
                    query: $state.actionsQuery,
                    selectedIndex: $state.selectedActionIndex,
                    onExecute: { action in
                        closeActionsMenu()
                        execute(action, for: selectedItem)
                    },
                    onDismiss: {
                        closeActionsMenu()
                    }
                )
                .padding(.trailing, 12)
                .padding(.bottom, 48)
                .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .bottomTrailing)))
            }
        }
        .animation(.easeOut(duration: 0.12), value: state.isActionsMenuOpen)
        .frame(width: 780, height: 520)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .onChange(of: state.focusToken) { _, _ in
            DispatchQueue.main.async { searchFocused = true }
        }
        .onChange(of: state.isActionsMenuOpen) { _, isOpen in
            if !isOpen {
                DispatchQueue.main.async { searchFocused = true }
            }
        }
        .onChange(of: state.query) { _, _ in
            state.selectedIndex = 0
        }
        .onChange(of: state.filter) { _, _ in
            state.selectedIndex = 0
        }
        .onChange(of: filtered.count) { _, newCount in
            if newCount == 0 {
                state.selectedIndex = 0
                state.isActionsMenuOpen = false
            } else if state.selectedIndex >= newCount {
                state.selectedIndex = newCount - 1
            }
        }
        .onAppear {
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private func closeActionsMenu() {
        state.isActionsMenuOpen = false
        state.actionsQuery = ""
        state.selectedActionIndex = 0
    }

    private func execute(_ action: HistoryActionItem, for item: HistoryItem) {
        switch action.id {
        case .paste: onSelect(item)
        case .copy: onCopyOnly(item)
        case .pasteAndKeepOpen: onPasteAndKeepOpen(item)
        case .downloadLAN: onDownloadLAN(item)
        case .broadcast: onBroadcast(item)
        case .openPreview: onPreview(item)
        case .revealInFinder: onRevealInFinder(item)
        case .saveToDownloads: onSave(item)
        case .saveAs: onSaveAs(item)
        case .delete: onDelete(item)
        }
    }

    // MARK: Top Bars

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search clipboard history…", text: $state.query)
                .textFieldStyle(.plain)
                .font(.system(size: 14))
                .focused($searchFocused)
            if !state.query.isEmpty {
                Button {
                    state.query = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            if isPaired {
                groupBadge
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private var groupBadge: some View {
        if allGroups.count > 1 {
            Menu {
                ForEach(allGroups) { grp in
                    Button {
                        onSwitchGroup(grp.id)
                    } label: {
                        if grp.active {
                            Label(grp.name, systemImage: "checkmark")
                        } else {
                            Text(grp.name)
                        }
                    }
                }
            } label: {
                HStack(spacing: 4) {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 6, height: 6)
                    Text(activeGroupName)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.system(size: 9))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(.quaternary.opacity(0.7), in: Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(String(localized: "Switch active broadcast group"))
        } else {
            HStack(spacing: 4) {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                Text(activeGroupName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(.quaternary.opacity(0.6), in: Capsule())
        }
    }

    private var filterBar: some View {
        HStack(spacing: 6) {
            filterChip(.all, title: String(localized: "All"), shortcut: "⌘1")
            filterChip(.local, title: String(localized: "Local"), shortcut: "⌘2")
            filterChip(.group, title: String(localized: "Group"), shortcut: "⌘3")
            Spacer()
            if !store.items.isEmpty {
                Text("\(filtered.count)/\(store.items.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    private func filterChip(_ filter: HistoryFilter, title: String, shortcut: String) -> some View {
        let active = state.filter == filter
        let count = store.count(for: filter)
        return Button {
            state.filter = filter
        } label: {
            HStack(spacing: 4) {
                Text(title)
                    .font(.caption.weight(active ? .semibold : .medium))
                Text("\(count)")
                    .font(.caption2.monospacedDigit())
                    .opacity(active ? 0.85 : 0.65)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(
                active ? Color.accentColor : Color.primary.opacity(0.06),
                in: Capsule()
            )
            .foregroundStyle(active ? Color.white : Color.primary)
        }
        .buttonStyle(.plain)
        .help("\(title) (\(shortcut))")
    }

    // MARK: Date-Grouped Compact List

    @ViewBuilder
    private var itemList: some View {
        if filtered.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                Text(emptyMessage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(sections) { section in
                            Text(section.bucket.title)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 10)
                                .padding(.top, section.bucket == sections.first?.bucket ? 4 : 10)
                                .padding(.bottom, 3)

                            ForEach(section.entries) { entry in
                                row(for: entry.item, index: entry.index, isSelected: entry.index == state.selectedIndex)
                                    .id(entry.item.id)
                                    .onHover { hovering in
                                        hoveredID = hovering ? entry.item.id : (hoveredID == entry.item.id ? nil : hoveredID)
                                    }
                                    .onTapGesture(count: 2) {
                                        state.selectedIndex = entry.index
                                        if entry.item.needsLANDownload {
                                            onDownloadLAN(entry.item)
                                        } else {
                                            onSelect(entry.item)
                                        }
                                    }
                                    .onTapGesture {
                                        state.selectedIndex = entry.index
                                    }
                                    .contextMenu {
                                        contextMenuContent(for: entry.item)
                                    }
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 6)
                }
                .onChange(of: state.selectedIndex) { _, newIndex in
                    if filtered.indices.contains(newIndex) {
                        withAnimation(.easeOut(duration: 0.1)) {
                            proxy.scrollTo(filtered[newIndex].id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func contextMenuContent(for item: HistoryItem) -> some View {
        let actions = HistoryActionCatalog.actions(
            for: item,
            targetAppName: state.previousAppName,
            autoPasteEnabled: store.autoPasteEnabled,
            isPaired: isPaired,
            activeGroupName: activeGroupName
        )
        ForEach(Array(actions.enumerated()), id: \.element.id) { idx, action in
            if idx > 0 && actions[idx - 1].section != action.section {
                Divider()
            }
            Button(role: action.isDestructive ? .destructive : nil) {
                execute(action, for: item)
            } label: {
                Text(action.title)
            }
            .disabled(action.isDisabled)
        }
    }

    private var emptyMessage: String {
        if !state.query.isEmpty {
            return String(localized: "No matching items")
        }
        switch state.filter {
        case .all: return String(localized: "No clipboard history yet")
        case .local: return String(localized: "No local copies yet")
        case .group: return String(localized: "No shared group items yet")
        }
    }

    private func row(for item: HistoryItem, index: Int, isSelected: Bool) -> some View {
        let isHovered = hoveredID == item.id
        let isDimmed = item.sourceFileMissing
        return HStack(spacing: 9) {
            HistoryRowLeadingVisual(store: store, model: model, item: item, isSelected: isSelected)
                .opacity(isDimmed ? 0.5 : 1)

            Text(item.summaryTitle)
                .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                .lineLimit(1)
                .truncationMode(item.isFile ? .middle : .tail)
                .foregroundStyle(isDimmed ? .secondary : .primary)

            Spacer(minLength: 4)

            HistoryRowBadge(item: item, isSelected: isSelected)

            if state.broadcastingItemID == item.id {
                ProgressView()
                    .controlSize(.mini)
            } else if item.isSynced {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                    .help(String(localized: "Synced · \(activeGroupName)"))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    isSelected
                        ? Color.primary.opacity(0.13)
                        : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                )
        )
        .contentShape(Rectangle())
    }
}
