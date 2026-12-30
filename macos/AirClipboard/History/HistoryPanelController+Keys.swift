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

    internal func actions(for item: HistoryItem) -> [HistoryActionItem] {
        let isPaired = model.attachment == .attached && (model.status?.paired ?? false)
        let groupName = model.status?.activeGroupName ?? String(localized: "Group")
        return HistoryActionCatalog.actions(
            for: item,
            targetAppName: state.previousAppName,
            autoPasteEnabled: store.autoPasteEnabled,
            isPaired: isPaired,
            activeGroupName: groupName
        )
    }

    internal func closeActionsMenu() {
        state.isActionsMenuOpen = false
        state.actionsQuery = ""
        state.selectedActionIndex = 0
    }

    internal func handleActionsMenuKeyDown(_ event: NSEvent, selectedItem: HistoryItem) -> Bool {
        let flags = HistoryActionCatalog.normalizedModifiers(event.modifierFlags)
        let keyCode = Int(event.keyCode)
        let allActions = actions(for: selectedItem)
        let filteredActions = HistoryActionCatalog.filter(allActions, query: state.actionsQuery)

        if flags == .command && keyCode == kVK_ANSI_K {
            closeActionsMenu()
            return true
        }

        if let matched = HistoryActionCatalog.matchingAction(
            keyCode: keyCode,
            modifiers: flags,
            in: allActions,
            requireModifiers: true
        ) {
            if !matched.isDisabled {
                closeActionsMenu()
                executeAction(matched, for: selectedItem)
            }
            return true
        }

        guard flags.isEmpty else { return false }

        switch keyCode {
        case kVK_Escape:
            closeActionsMenu()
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
            if !chosen.isDisabled {
                closeActionsMenu()
                executeAction(chosen, for: selectedItem)
            }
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
        let flags = HistoryActionCatalog.normalizedModifiers(event.modifierFlags)
        let keyCode = Int(event.keyCode)
        let filtered = store.filteredItems(matching: state.query, filter: state.filter)
        let selectedItem = filtered.indices.contains(state.selectedIndex) ? filtered[state.selectedIndex] : nil

        if state.isActionsMenuOpen {
            guard let selectedItem else {
                closeActionsMenu()
                return true
            }
            return handleActionsMenuKeyDown(event, selectedItem: selectedItem)
        }

        if flags == .command {
            switch keyCode {
            case kVK_ANSI_K:
                guard selectedItem != nil else { return true }
                state.actionsQuery = ""
                state.selectedActionIndex = 0
                state.isActionsMenuOpen = true
                return true
            case kVK_ANSI_C:
                if hasSelectedPreviewText() { return false }
                guard let selectedItem else { return true }
                select(selectedItem, paste: false)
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

        if let selectedItem,
           let matched = HistoryActionCatalog.matchingAction(
               keyCode: keyCode,
               modifiers: flags,
               in: actions(for: selectedItem)
           ) {
            executeAction(matched, for: selectedItem)
            return true
        }

        guard flags.isEmpty else { return false }

        switch keyCode {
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
