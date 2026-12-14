import AirClipboardKit
import SwiftUI

struct RecentHistorySection: View {
    let targetName: String
    @Environment(AppModel.self) private var model
    @State private var confirmingClear = false

    private var previewItems: [ClipboardHistoryItem] {
        Array(model.history.prefix(5))
    }

    var body: some View {
        Section {
            if previewItems.isEmpty {
                Text("Copied, pushed, and pulled text appears here.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(previewItems) { item in
                    ClipboardHistoryRow(
                        item: item,
                        targetName: targetName,
                        busy: model.busy,
                        onPush: { Task { await model.pushHistoryItem(item) } },
                        onCopy: { model.copyHistoryItem(item) },
                        onDelete: { model.deleteHistoryItem(id: item.id) }
                    )
                }

                if model.history.count > 5 {
                    NavigationLink {
                        ClipboardHistoryListView(targetName: targetName)
                    } label: {
                        Text("View All (\(model.history.count))")
                            .font(.subheadline)
                    }
                }
            }
        } header: {
            HStack {
                Text("Recent")
                Spacer()
                if !model.history.isEmpty {
                    Button("Clear") { confirmingClear = true }
                        .font(.footnote)
                }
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
}

struct ClipboardHistoryListView: View {
    let targetName: String
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var confirmingClear = false

    private var filteredItems: [ClipboardHistoryItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return model.history }
        return model.history.filter {
            $0.text.localizedCaseInsensitiveContains(trimmed)
                || ($0.deviceName?.localizedCaseInsensitiveContains(trimmed) ?? false)
        }
    }

    var body: some View {
        Group {
            if model.history.isEmpty {
                ContentUnavailableView(
                    "No Clipboard History",
                    systemImage: "clock.arrow.circlepath",
                    description: Text("Copied, pushed, and pulled text appears here.")
                )
            } else if filteredItems.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                List {
                    ForEach(filteredItems) { item in
                        ClipboardHistoryRow(
                            item: item,
                            targetName: targetName,
                            busy: model.busy,
                            onPush: { Task { await model.pushHistoryItem(item) } },
                            onCopy: { model.copyHistoryItem(item) },
                            onDelete: { model.deleteHistoryItem(id: item.id) }
                        )
                    }
                }
            }
        }
        .navigationTitle("Clipboard History")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Search history")
        .toolbar {
            if !model.history.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Clear All", role: .destructive) {
                        confirmingClear = true
                    }
                }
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
}

struct ClipboardHistoryRow: View {
    let item: ClipboardHistoryItem
    let targetName: String
    let busy: Bool
    let onPush: () -> Void
    let onCopy: () -> Void
    let onDelete: () -> Void

    var body: some View {
        Button(action: onCopy) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.previewText)
                        .font(.subheadline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 4) {
                        Image(systemName: item.source.symbolName)
                        Text(item.deviceName ?? item.source.localizedLabel)
                        Text("·")
                        Text(item.timestamp, format: .relative(presentation: .numeric))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "arrow.up.circle")
                    .font(.title3)
                    .foregroundStyle(busy ? AnyShapeStyle(.secondary) : AnyShapeStyle(.tint))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(busy)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button("Delete", role: .destructive, action: onDelete)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button("Copy", action: onCopy)
                .tint(.blue)
        }
        .contextMenu {
            Button(action: onPush) {
                Label("Push to \(targetName)", systemImage: "arrow.up.circle")
            }
            .disabled(busy)

            Button(action: onCopy) {
                Label("Copy to iPhone", systemImage: "doc.on.doc")
            }

            Divider()

            Button(role: .destructive, action: onDelete) {
                Label("Delete", systemImage: "trash")
            }
        }
    }
}

private extension ClipboardHistoryItem {
    var previewText: String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private extension ClipboardHistorySource {
    var symbolName: String {
        switch self {
        case .clipboard: "doc.on.clipboard"
        case .pushed: "arrow.up.circle"
        case .pulled: "arrow.down.circle"
        case .shared: "square.and.arrow.up"
        }
    }

    var localizedLabel: String {
        switch self {
        case .clipboard: String(localized: "Clipboard")
        case .pushed: String(localized: "Pushed")
        case .pulled: String(localized: "Pulled")
        case .shared: String(localized: "Shared")
        }
    }
}
