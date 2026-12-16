import SwiftUI

struct HistorySearchBar: View {
    @Binding var query: String
    @FocusState private var focused: Bool
    var showsShortcuts = false
    var onShortcuts: () -> Void = {}

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search history", text: $query)
                    .focused($focused)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .submitLabel(.search)
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Label("Clear", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                    }.foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 17)
            .frame(height: 52)
            .airGlassSurface(in: Capsule())
            if focused {
                Button("Cancel") {
                    query = ""
                    focused = false
                }.airGlassButton()
            } else if showsShortcuts {
                Button(action: onShortcuts) {
                    Label("Shortcuts", systemImage: "bolt.fill")
                        .labelStyle(.iconOnly)
                        .font(.title3)
                        .foregroundStyle(.indigo)
                        .frame(width: 52, height: 52)
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .airGlassSurface(in: Circle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

struct HistoryDeleteButton: View {
    let count: Int
    let action: () -> Void
    @State private var confirming = false

    var body: some View {
        Button { confirming = true } label: {
            Label("Delete", systemImage: "trash")
                .labelStyle(.iconOnly)
                .foregroundStyle(.red)
                .font(.title3)
                .frame(width: 52, height: 52)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .airGlassSurface(in: Circle())
        .confirmationDialog(count == 1 ? "Delete this item for all devices?" : "Delete \(count) items for all devices?", isPresented: $confirming, titleVisibility: .visible) {
            Button("Delete", role: .destructive, action: action)
        }
    }
}

struct HistorySelectionBatchBar: View {
    let selectedCount: Int
    let onStar: () -> Void
    let onArchive: () -> Void
    let onDelete: () -> Void
    var isArchiveFilter = false

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 0) {
                Button(action: onStar) {
                    Label("Star", systemImage: "star")
                        .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                }
                Button(action: onArchive) {
                    Label(isArchiveFilter ? "Unarchive" : "Archive",
                          systemImage: isArchiveFilter ? "tray.and.arrow.up" : "archivebox")
                        .frame(maxWidth: .infinity, minHeight: 52).contentShape(Rectangle())
                }
            }
            .font(.callout.weight(.medium))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .buttonStyle(.plain)
            .airGlassSurface(in: Capsule())
            HistoryDeleteButton(count: selectedCount, action: onDelete)
        }
        .disabled(selectedCount == 0)
        .opacity(selectedCount == 0 ? 0.55 : 1)
    }
}
