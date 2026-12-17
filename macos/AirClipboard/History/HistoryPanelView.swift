import SwiftUI

struct HistoryPanelView: View {
    @ObservedObject var store: ClipboardHistoryStore
    @ObservedObject var state: HistoryPanelState
    let onSelect: (HistoryItem) -> Void
    let onCopyOnly: (HistoryItem) -> Void
    let onSave: (HistoryItem) -> Void
    let onSaveAs: (HistoryItem) -> Void
    let onDelete: (HistoryItem) -> Void
    let onClose: () -> Void

    @FocusState private var searchFocused: Bool

    private var filtered: [HistoryItem] {
        store.filteredItems(matching: state.query)
    }

    private var selectedItem: HistoryItem? {
        guard filtered.indices.contains(state.selectedIndex) else { return nil }
        return filtered[state.selectedIndex]
    }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            itemList
            Divider()
            footerBar
        }
        .frame(width: 480, height: 420)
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
        .onAppear {
            DispatchQueue.main.async { searchFocused = true }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField("Search clipboard history…", text: $state.query)
                .textFieldStyle(.plain)
                .font(.system(size: 15))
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
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    @ViewBuilder
    private var itemList: some View {
        if filtered.isEmpty {
            VStack(spacing: 6) {
                Image(systemName: "doc.on.clipboard")
                    .font(.title2)
                    .foregroundStyle(.tertiary)
                Text(state.query.isEmpty ? "No clipboard history yet" : "No matching items")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 2) {
                        ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                            row(for: item, isSelected: index == state.selectedIndex)
                                .id(item.id)
                                .onTapGesture {
                                    state.selectedIndex = index
                                    onSelect(item)
                                }
                                .contextMenu {
                                    Button("Paste (⏎)") { onSelect(item) }
                                    Button("Copy (⌘C)") { onCopyOnly(item) }
                                    if item.isImage || item.isFile {
                                        Button("Save to Downloads (⌘S)") { onSave(item) }
                                        Button("Save As… (⇧⌘S)") { onSaveAs(item) }
                                    }
                                    Divider()
                                    Button("Delete from Group (⌘⌫)", role: .destructive) {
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

    private func row(for item: HistoryItem, isSelected: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            if item.isImage {
                imageThumbnail(for: item, isSelected: isSelected)
            } else if item.isFile {
                Image(systemName: "doc.fill")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.white : Color.accentColor)
                    .frame(width: 40, height: 40)
                    .background(
                        isSelected ? Color.white.opacity(0.18) : Color.secondary.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                    )
            }

            VStack(alignment: .leading, spacing: 3) {
                if item.isImage || item.isFile {
                    Text(item.mediaSummary)
                        .font(.system(.callout, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(isSelected ? .white : .primary)
                } else {
                    Text(previewText(item.text))
                        .font(.system(.callout))
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .foregroundStyle(isSelected ? .white : .primary)
                }

                HStack(spacing: 6) {
                    Text(item.source)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(
                            isSelected
                                ? Color.white.opacity(0.22)
                                : (item.isLocal ? Color.secondary.opacity(0.16) : Color.accentColor.opacity(0.16)),
                            in: Capsule()
                        )
                        .foregroundStyle(
                            isSelected ? Color.white : (item.isLocal ? Color.secondary : Color.accentColor)
                        )

                    Text(item.timestamp, style: .relative)
                        .font(.caption2)
                        .foregroundStyle(isSelected ? Color.white.opacity(0.8) : Color.secondary)
                }
            }

            Spacer(minLength: 4)

            if isSelected {
                Text("⏎")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : Color.clear)
        )
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func imageThumbnail(for item: HistoryItem, isSelected: Bool) -> some View {
        if let thumb = store.thumbnail(for: item.remoteID) {
            Image(nsImage: thumb)
                .resizable()
                .aspectRatio(contentMode: .fill)
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(isSelected ? Color.white.opacity(0.35) : Color.primary.opacity(0.1), lineWidth: 0.5)
                )
        } else {
            Image(systemName: "photo")
                .font(.title3)
                .foregroundStyle(isSelected ? Color.white.opacity(0.85) : Color.secondary)
                .frame(width: 40, height: 40)
                .background(
                    isSelected ? Color.white.opacity(0.18) : Color.secondary.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 6, style: .continuous)
                )
        }
    }

    private var footerBar: some View {
        HStack {
            Text(footerHintText)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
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
        if let selected = selectedItem, selected.isImage || selected.isFile {
            return String(localized: "⏎ Paste · ⌘C Copy · ⌘S Save · ⌘⌫ Delete · Esc")
        }
        return String(localized: "⏎ Paste · ⌘C Copy · ⌘⌫ Delete · Esc")
    }

    private func previewText(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\r\n", with: " ")
            .replacingOccurrences(of: "\n", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
