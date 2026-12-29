import SwiftUI

struct HistoryPanelFooterBar: View {
    @ObservedObject var state: HistoryPanelState
    let selectedItem: HistoryItem?
    let autoPasteEnabled: Bool
    let onPrimaryAction: (HistoryItem) -> Void
    let onToggleActionsMenu: () -> Void

    @State private var hoveringPrimaryAction = false
    @State private var hoveringActionsButton = false

    var body: some View {
        HStack(spacing: 10) {
            if let toast = state.toastMessage {
                HStack(spacing: 6) {
                    Image(systemName: state.toastIsError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                        .font(.caption)
                    Text(toast)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                .foregroundStyle(state.toastIsError ? Color.red : Color.green)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    (state.toastIsError ? Color.red : Color.green).opacity(0.12),
                    in: Capsule()
                )
                .transition(.opacity)
            } else {
                HStack(spacing: 6) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.caption)
                        .foregroundStyle(Color.accentColor)
                    Text("Clipboard History")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.primary.opacity(0.06), in: Capsule())
            }

            Spacer()

            if let selectedItem {
                raycastActionCapsule(for: selectedItem)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func raycastActionCapsule(for item: HistoryItem) -> some View {
        let primaryTitle = HistoryActionCatalog.primaryActionTitle(
            for: item,
            targetAppName: state.previousAppName,
            autoPasteEnabled: autoPasteEnabled
        )
        let primaryDisabled = item.sourceFileMissing
        return HStack(spacing: 0) {
            Button {
                onPrimaryAction(item)
            } label: {
                HStack(spacing: 6) {
                    Text(primaryTitle)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    KeycapBadgeView(keys: ["↵"], highlighted: hoveringPrimaryAction)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    hoveringPrimaryAction ? Color.primary.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(primaryDisabled)
            .opacity(primaryDisabled ? 0.45 : 1)
            .onHover { hoveringPrimaryAction = $0 }

            Divider()
                .frame(height: 16)
                .opacity(0.5)

            Button {
                onToggleActionsMenu()
            } label: {
                HStack(spacing: 6) {
                    Text("Actions")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(state.isActionsMenuOpen ? Color.accentColor : .primary)
                    KeycapBadgeView(keys: ["⌘", "K"], highlighted: hoveringActionsButton || state.isActionsMenuOpen)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(
                    (hoveringActionsButton || state.isActionsMenuOpen) ? Color.primary.opacity(0.08) : Color.clear,
                    in: RoundedRectangle(cornerRadius: 7, style: .continuous)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { hoveringActionsButton = $0 }
        }
        .padding(2)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.75)
        )
    }
}
