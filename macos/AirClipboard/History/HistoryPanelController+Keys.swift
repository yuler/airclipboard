import AppKit
import Carbon.HIToolbox

extension HistoryPanelController {
    internal func executeAction(_ action: HistoryActionItem, for item: HistoryItem) {
        guard !action.isDisabled else { return }
        switch action.id {
        case .paste: select(item, paste: true)
        case .copy: select(item, paste: false)
        case .pasteAndKeepOpen: select(item, paste: true, keepOpen: true)
        case .downloadLAN: downloadLAN(item)
        case .broadcast: broadcast(item)
        case .openPreview: preview(item)
        case .revealInFinder: revealInFinder(item)
        case .saveToDownloads: save(item, saveAs: false)
        case .saveAs: save(item, saveAs: true)
        case .delete: deleteItem(item)
        }
    }

    internal func handleActionsMenuKeyDown(_ event: NSEvent, selectedItem: HistoryItem) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let isPaired = model.attachment == .attached && (model.status?.paired ?? false)
        let groupName = model.status?.activeGroupName ?? String(localized: "Group")
        let allActions = HistoryActionCatalog.actions(
            for: selectedItem,
            targetAppName: state.previousAppName,
            autoPasteEnabled: store.autoPasteEnabled,
            isPaired: isPaired,
            activeGroupName: groupName
        )
        let filteredActions = HistoryActionCatalog.filter(allActions, query: state.actionsQuery)

        if flags == .command && Int(event.keyCode) == kVK_ANSI_K {
            state.isActionsMenuOpen = false
            state.actionsQuery = ""
            state.selectedActionIndex = 0
            return true
        }

        switch Int(event.keyCode) {
        case kVK_Escape:
            state.isActionsMenuOpen = false
            state.actionsQuery = ""
            state.selectedActionIndex = 0
            return true
        case kVK_DownArrow:
            guard !filteredActions.isEmpty else { return true }
            state.selectedActionIndex = min(state.selectedActionIndex + 1, filteredActions.count - 1)
            return true
        case kVK_UpArrow:
            guard !filteredActions.isEmpty else { return true }
            state.selectedActionIndex = max(state.selectedActionIndex - 1, 0)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard filteredActions.indices.contains(state.selectedActionIndex) else { return true }
            let chosen = filteredActions[state.selectedActionIndex]
            state.isActionsMenuOpen = false
            state.actionsQuery = ""
            state.selectedActionIndex = 0
            executeAction(chosen, for: selectedItem)
            return true
        default:
            return false
        }
    }

    internal func hasSelectedPreviewText() -> Bool {
        guard let textView = panel?.firstResponder as? NSTextView else { return false }
        return textView.selectedRange().length > 0
    }

    internal func handleKeyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let filtered = store.filteredItems(matching: state.query, filter: state.filter)

        if state.isActionsMenuOpen {
            guard filtered.indices.contains(state.selectedIndex) else {
                state.isActionsMenuOpen = false
                return true
            }
            return handleActionsMenuKeyDown(event, selectedItem: filtered[state.selectedIndex])
        }

        if flags == .command {
            switch Int(event.keyCode) {
            case kVK_ANSI_K:
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                state.actionsQuery = ""
                state.selectedActionIndex = 0
                state.isActionsMenuOpen = true
                return true
            case kVK_Return, kVK_ANSI_KeypadEnter:
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                select(filtered[state.selectedIndex], paste: false)
                return true
            case kVK_ANSI_B:
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                broadcast(filtered[state.selectedIndex])
                return true
            case kVK_ANSI_C:
                if hasSelectedPreviewText() { return false }
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                select(filtered[state.selectedIndex], paste: false)
                return true
            case kVK_ANSI_O:
                guard filtered.indices.contains(state.selectedIndex) else { return false }
                let item = filtered[state.selectedIndex]
                guard item.isImage || item.isFile else { return false }
                preview(item)
                return true
            case kVK_ANSI_S:
                guard filtered.indices.contains(state.selectedIndex) else { return false }
                let item = filtered[state.selectedIndex]
                guard item.isImage || item.isFile else { return false }
                save(item, saveAs: false)
                return true
            case kVK_ANSI_1:
                state.filter = .all
                return true
            case kVK_ANSI_2:
                state.filter = .local
                return true
            case kVK_ANSI_3:
                state.filter = .group
                return true
            case kVK_Delete, kVK_ForwardDelete:
                guard filtered.indices.contains(state.selectedIndex) else { return true }
                deleteItem(filtered[state.selectedIndex])
                return true
            case kVK_ANSI_Comma:
                if let onOpenSettings {
                    close()
                    onOpenSettings()
                    return true
                }
                return false
            default:
                break
            }
        }

        if flags == .option, Int(event.keyCode) == kVK_Return || Int(event.keyCode) == kVK_ANSI_KeypadEnter {
            guard filtered.indices.contains(state.selectedIndex) else { return true }
            select(filtered[state.selectedIndex], paste: true, keepOpen: true)
            return true
        }

        if flags == [.command, .shift] {
            switch Int(event.keyCode) {
            case kVK_ANSI_S:
                guard filtered.indices.contains(state.selectedIndex) else { return false }
                let item = filtered[state.selectedIndex]
                guard item.isImage || item.isFile else { return false }
                save(item, saveAs: true)
                return true
            case kVK_ANSI_R:
                guard filtered.indices.contains(state.selectedIndex) else { return false }
                let item = filtered[state.selectedIndex]
                guard item.isFile else { return false }
                revealInFinder(item)
                return true
            default:
                break
            }
        }

        switch Int(event.keyCode) {
        case kVK_Escape:
            close()
            return true
        case kVK_DownArrow:
            guard !filtered.isEmpty else { return true }
            state.selectedIndex = min(state.selectedIndex + 1, filtered.count - 1)
            return true
        case kVK_UpArrow:
            guard !filtered.isEmpty else { return true }
            state.selectedIndex = max(state.selectedIndex - 1, 0)
            return true
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard filtered.indices.contains(state.selectedIndex) else { return true }
            let item = filtered[state.selectedIndex]
            if item.needsLANDownload {
                downloadLAN(item)
            } else {
                select(item, paste: true)
            }
            return true
        default:
            return false
        }
    }

    internal static func synthesizePaste() {
        guard let source = CGEventSource(stateID: .hidSystemState),
              let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
