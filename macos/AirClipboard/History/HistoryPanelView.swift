import SwiftUI

struct HistoryPanelView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var state: HistoryPanelState
    @ObservedObject var model: AppModel
    let onSelect: (HistoryItem) -> Void
    let onBroadcast: (HistoryItem) -> Void
    let onCopyOnly: (HistoryItem) -> Void
    let onPreview: (HistoryItem) -> Void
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

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            filterBar
            Divider()
            HStack(spacing: 0) {
                itemList
                    .frame(width: 310)
                Divider()
                HistoryPreviewPane(
                    store: store,
                    model: model,
                    item: selectedItem,
                    activeGroupName: activeGroupName,
                    isPaired: isPaired,
                    isBroadcasting: selectedItem != nil && state.broadcastingItemID == selectedItem?.id,
                    onPaste: onSelect,
                    onBroadcast: onBroadcast,
                    onPreview: onPreview,
                    onDelete: onDelete
                )
            }
            Divider()
            footerBar
        }
        .frame(width: 740, height: 480)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onChange(of: state.focusToken) { _, _ in
            DispatchQueue.main.async { searchFocused = true }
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
            } else if state.selectedIndex >= newCount {
                state.selectedIndex = newCount - 1
            }
        }
        .onAppear {
            DispatchQueue.main.async { searchFocused = true }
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

    // MARK: List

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
                    LazyVStack(spacing: 2) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                            row(for: item, index: index, isSelected: index == state.selectedIndex)
                                .id(item.id)
                                .onHover { hovering in
                                    hoveredID = hovering ? item.id : (hoveredID == item.id ? nil : hoveredID)
                                }
                                .onTapGesture(count: 2) {
                                    state.selectedIndex = index
                                    onSelect(item)
                                }
                                .onTapGesture {
                                    state.selectedIndex = index
                                }
                                .contextMenu {
                                    Button(store.autoPasteEnabled ? "Paste" : "Copy") { onSelect(item) }
                                    Button("Copy (⌘C)") { onCopyOnly(item) }
                                    if item.isImage {
                                        Button("Open in Preview (⌘O)") { onPreview(item) }
                                    }
                                    if item.isImage || item.isFile {
                                        Button("Save to Downloads (⌘S)") { onSave(item) }
                                        Button("Save As… (⇧⌘S)") { onSaveAs(item) }
                                    }
                                    if isPaired && item.kind != .file {
                                        Button(item.isSynced ? "Re-broadcast to \(activeGroupName)" : "Broadcast to \(activeGroupName)") {
                                            onBroadcast(item)
                                        }
                                    }
                                    Divider()
                                    Button(item.isSynced ? "Delete from Group" : "Delete", role: .destructive) {
                                        onDelete(item)
                                    }
                                }
                        }
                    }
                    .padding(6)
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
        return HStack(alignment: .center, spacing: 8) {
            rowLeadingVisual(for: item, isSelected: isSelected)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.summaryTitle)
                    .font(.system(size: 12.5))
                    .lineLimit(2)
                    .truncationMode(.tail)
                    .foregroundStyle(isSelected ? .white : .primary)

                HStack(spacing: 5) {
                    Circle()
                        .fill(isSelected ? Color.white.opacity(0.9) : (item.isSynced ? Color.green : Color.secondary.opacity(0.6)))
                        .frame(width: 5, height: 5)

                    Text(item.isSynced ? item.source : String(localized: "Local"))
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(isSelected ? Color.white.opacity(0.9) : (item.isSynced ? Color.accentColor : Color.secondary))
                        .lineLimit(1)

                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.6) : Color.secondary.opacity(0.6))

                    Text(item.timestamp, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 2)

            if isPaired && item.kind != .file && (isHovered || isSelected) {
                Button {
                    state.selectedIndex = index
                    onBroadcast(item)
                } label: {
                    if state.broadcastingItemID == item.id {
                        ProgressView()
                            .controlSize(.mini)
                    } else {
                        Image(systemName: item.isSynced ? "arrow.clockwise.circle" : "arrow.up.right.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                    }
                }
                .buttonStyle(.plain)
                .help(item.isSynced
                    ? String(localized: "Re-broadcast to \(activeGroupName)")
                    : String(localized: "Broadcast to \(activeGroupName) (⌘⏎)"))
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func rowLeadingVisual(for item: HistoryItem, isSelected: Bool) -> some View {
        switch item.kind {
        case .image:
            if let img = store.image(for: item) ?? store.thumbnail(for: item.remoteID) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 42, height: 32)
                    .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(isSelected ? Color.white.opacity(0.4) : Color.primary.opacity(0.12), lineWidth: 0.75)
                    )
            } else {
                Image(systemName: "photo")
                    .font(.system(size: 15))
                    .frame(width: 42, height: 32)
                    .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                    .foregroundStyle(isSelected ? .white : .secondary)
                    .onAppear {
                        if let remoteID = item.remoteID {
                            model.loadThumbnailIfNeeded(id: remoteID, savedPath: item.imagePath)
                        }
                    }
            }
        case .file:
            Image(systemName: "doc.fill")
                .font(.system(size: 15))
                .frame(width: 30, height: 30)
                .background(
                    (isSelected ? Color.white.opacity(0.2) : Color.accentColor.opacity(0.12)),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .foregroundStyle(isSelected ? .white : Color.accentColor)
        case .text:
            EmptyView()
        }
    }

    // MARK: Footer

    private var footerBar: some View {
        HStack(spacing: 8) {
            if let toast = state.toastMessage {
                HStack(spacing: 5) {
                    Image(systemName: state.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption2)
                    Text(toast)
                        .font(.caption2.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(state.toastIsError ? Color.red : Color.green)
                .transition(.opacity)
            } else {
                Text(footerHintText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !store.items.isEmpty {
                Text("\(filtered.count)/\(store.items.count)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    private var footerHintText: String {
        if let selected = selectedItem {
            if selected.isImage {
                return String(localized: "↑↓ · ⏎ Paste · ⌘O Preview · ⌘C Copy · ⌘S Save · Esc")
            }
            if selected.isFile {
                return String(localized: "↑↓ · ⏎ Paste · ⌘C Copy · ⌘S Save · ⌘⏎ Broadcast · Esc")
            }
        }
        return String(localized: "↑↓ Navigate · ⏎ Paste · ⌘⏎ Broadcast · ⌘⌫ Delete · Esc Close")
    }
}
