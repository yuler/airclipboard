import AppKit
import Carbon.HIToolbox
import SwiftUI

enum HistoryDateBucket: Int, CaseIterable, Identifiable, Sendable {
    case today = 0
    case yesterday = 1
    case previous7Days = 2
    case previous30Days = 3
    case older = 4

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .today: return String(localized: "Today")
        case .yesterday: return String(localized: "Yesterday")
        case .previous7Days: return String(localized: "Previous 7 Days")
        case .previous30Days: return String(localized: "Previous 30 Days")
        case .older: return String(localized: "Older")
        }
    }

    static func bucket(for date: Date, now: Date = Date(), calendar: Calendar = .current) -> HistoryDateBucket {
        if calendar.isDate(date, inSameDayAs: now) {
            return .today
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return .yesterday
        }
        let startOfToday = calendar.startOfDay(for: now)
        if let sevenDaysAgo = calendar.date(byAdding: .day, value: -7, to: startOfToday),
           date >= sevenDaysAgo {
            return .previous7Days
        }
        if let thirtyDaysAgo = calendar.date(byAdding: .day, value: -30, to: startOfToday),
           date >= thirtyDaysAgo {
            return .previous30Days
        }
        return .older
    }
}

struct HistoryIndexedItem: Identifiable {
    let index: Int
    let item: HistoryItem
    var id: UUID { item.id }
}

struct HistoryDateSection: Identifiable {
    let bucket: HistoryDateBucket
    let entries: [HistoryIndexedItem]
    var id: HistoryDateBucket { bucket }

    static func group(_ items: [HistoryItem], now: Date = Date(), calendar: Calendar = .current) -> [HistoryDateSection] {
        var grouped: [HistoryDateBucket: [HistoryIndexedItem]] = [:]
        for (idx, item) in items.enumerated() {
            let bucket = HistoryDateBucket.bucket(for: item.timestamp, now: now, calendar: calendar)
            grouped[bucket, default: []].append(HistoryIndexedItem(index: idx, item: item))
        }
        return HistoryDateBucket.allCases.compactMap { bucket in
            guard let entries = grouped[bucket], !entries.isEmpty else { return nil }
            return HistoryDateSection(bucket: bucket, entries: entries)
        }
    }
}

// MARK: - Actions Catalog

enum HistoryActionID: String, Equatable, Hashable, Sendable {
    case paste
    case copy
    case pasteAndKeepOpen
    case downloadLAN
    case broadcast
    case openPreview
    case revealInFinder
    case saveToDownloads
    case saveAs
    case delete
}

struct HistoryActionShortcut: Equatable, Sendable {
    static let relevantModifierMask: NSEvent.ModifierFlags = [.command, .option, .control, .shift]

    let keyCodes: [Int]
    let modifiers: NSEvent.ModifierFlags
    let keycaps: [String]

    init(keyCodes: [Int], modifiers: NSEvent.ModifierFlags = [], keycaps: [String]) {
        self.keyCodes = keyCodes
        self.modifiers = modifiers.intersection(Self.relevantModifierMask)
        self.keycaps = keycaps
    }

    func matches(keyCode: Int, modifiers: NSEvent.ModifierFlags) -> Bool {
        keyCodes.contains(keyCode) && modifiers.intersection(Self.relevantModifierMask) == self.modifiers
    }
}

struct HistoryActionItem: Identifiable, Equatable, Sendable {
    let id: HistoryActionID
    let title: String
    let systemImage: String
    let shortcut: HistoryActionShortcut?
    let section: Int
    let isDestructive: Bool
    let isDisabled: Bool

    var shortcutKeys: [String] { shortcut?.keycaps ?? [] }

    init(
        id: HistoryActionID,
        title: String,
        systemImage: String,
        shortcut: HistoryActionShortcut? = nil,
        section: Int,
        isDestructive: Bool = false,
        isDisabled: Bool = false
    ) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
        self.shortcut = shortcut
        self.section = section
        self.isDestructive = isDestructive
        self.isDisabled = isDisabled
    }
}

enum HistoryActionCatalog {
    static func primaryActionTitle(
        for item: HistoryItem?,
        targetAppName: String?,
        autoPasteEnabled: Bool
    ) -> String {
        if let item, item.needsLANDownload {
            return String(localized: "Download (LAN)")
        }
        if autoPasteEnabled {
            if let app = targetAppName, !app.isEmpty {
                return String(localized: "Paste to \(app)")
            }
            return String(localized: "Paste")
        }
        return String(localized: "Copy to Clipboard")
    }

    static func actions(
        for item: HistoryItem,
        targetAppName: String?,
        autoPasteEnabled: Bool,
        isPaired: Bool,
        activeGroupName: String
    ) -> [HistoryActionItem] {
        var list: [HistoryActionItem] = []

        let canPaste = !item.sourceFileMissing && !item.needsLANDownload

        if item.needsLANDownload {
            list.append(HistoryActionItem(
                id: .downloadLAN,
                title: String(localized: "Download (LAN)"),
                systemImage: "arrow.down.circle",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_Return, kVK_ANSI_KeypadEnter],
                    keycaps: ["↵"]
                ),
                section: 0
            ))
        } else {
            let pasteTitle: String
            if autoPasteEnabled, let app = targetAppName, !app.isEmpty {
                pasteTitle = String(localized: "Paste to \(app)")
            } else if autoPasteEnabled {
                pasteTitle = String(localized: "Paste")
            } else {
                pasteTitle = String(localized: "Copy to Clipboard")
            }
            list.append(HistoryActionItem(
                id: .paste,
                title: pasteTitle,
                systemImage: autoPasteEnabled ? "doc.on.clipboard" : "doc.on.doc",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_Return, kVK_ANSI_KeypadEnter],
                    keycaps: ["↵"]
                ),
                section: 0,
                isDisabled: !canPaste
            ))

            list.append(HistoryActionItem(
                id: .copy,
                title: String(localized: "Copy to Clipboard"),
                systemImage: "doc.on.doc",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_Return, kVK_ANSI_KeypadEnter],
                    modifiers: .command,
                    keycaps: ["⌘", "↵"]
                ),
                section: 0,
                isDisabled: !canPaste
            ))

            if autoPasteEnabled {
                list.append(HistoryActionItem(
                    id: .pasteAndKeepOpen,
                    title: String(localized: "Paste and Keep Window Open"),
                    systemImage: "rectangle.on.rectangle",
                    shortcut: HistoryActionShortcut(
                        keyCodes: [kVK_Return, kVK_ANSI_KeypadEnter],
                        modifiers: .option,
                        keycaps: ["⌥", "↵"]
                    ),
                    section: 0,
                    isDisabled: !canPaste
                ))
            }
        }

        if isPaired && item.canBroadcast {
            list.append(HistoryActionItem(
                id: .broadcast,
                title: item.isSynced
                    ? String(localized: "Re-broadcast to \(activeGroupName)")
                    : String(localized: "Broadcast to \(activeGroupName)"),
                systemImage: item.isSynced ? "arrow.clockwise.circle" : "paperplane",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_ANSI_B],
                    modifiers: .command,
                    keycaps: ["⌘", "B"]
                ),
                section: 1
            ))
        }

        if item.isImage {
            list.append(HistoryActionItem(
                id: .openPreview,
                title: String(localized: "Open in Preview"),
                systemImage: "eye",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_ANSI_O],
                    modifiers: .command,
                    keycaps: ["⌘", "O"]
                ),
                section: 1
            ))
        } else if item.isFile && !item.sourceFileMissing && !item.needsLANDownload {
            list.append(HistoryActionItem(
                id: .openPreview,
                title: item.isVideo ? String(localized: "Play Video") : String(localized: "Open"),
                systemImage: item.isVideo ? "play.circle" : "arrow.up.forward.square",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_ANSI_O],
                    modifiers: .command,
                    keycaps: ["⌘", "O"]
                ),
                section: 1
            ))
        }

        if item.isFile, let path = item.imagePath, !path.isEmpty,
           FileManager.default.fileExists(atPath: path) {
            list.append(HistoryActionItem(
                id: .revealInFinder,
                title: String(localized: "Reveal in Finder"),
                systemImage: "folder",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_ANSI_R],
                    modifiers: [.command, .shift],
                    keycaps: ["⇧", "⌘", "R"]
                ),
                section: 1
            ))
        }

        if item.isImage || (item.isFile && !item.sourceFileMissing && !item.needsLANDownload) {
            list.append(HistoryActionItem(
                id: .saveToDownloads,
                title: String(localized: "Save to Downloads"),
                systemImage: "arrow.down.to.line",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_ANSI_S],
                    modifiers: .command,
                    keycaps: ["⌘", "S"]
                ),
                section: 1
            ))
            list.append(HistoryActionItem(
                id: .saveAs,
                title: String(localized: "Save As…"),
                systemImage: "square.and.arrow.down",
                shortcut: HistoryActionShortcut(
                    keyCodes: [kVK_ANSI_S],
                    modifiers: [.command, .shift],
                    keycaps: ["⇧", "⌘", "S"]
                ),
                section: 1
            ))
        }

        list.append(HistoryActionItem(
            id: .delete,
            title: item.isSynced
                ? String(localized: "Delete from Group")
                : String(localized: "Delete Entry"),
            systemImage: "trash",
            shortcut: HistoryActionShortcut(
                keyCodes: [kVK_Delete, kVK_ForwardDelete],
                modifiers: .command,
                keycaps: ["⌘", "⌫"]
            ),
            section: 2,
            isDestructive: true
        ))

        return list
    }

    static func normalizedModifiers(_ flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        flags.intersection(HistoryActionShortcut.relevantModifierMask)
    }

    static func matchingAction(
        keyCode: Int,
        modifiers: NSEvent.ModifierFlags,
        in actions: [HistoryActionItem],
        requireModifiers: Bool = false
    ) -> HistoryActionItem? {
        let normalized = normalizedModifiers(modifiers)
        if requireModifiers && normalized.isEmpty {
            return nil
        }
        return actions.first { action in
            action.shortcut?.matches(keyCode: keyCode, modifiers: normalized) == true
        }
    }

    static func filter(_ actions: [HistoryActionItem], query: String) -> [HistoryActionItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return actions }
        return actions.filter { $0.title.localizedCaseInsensitiveContains(trimmed) }
    }
}

// MARK: - Keycap Badge

struct KeycapBadgeView: View {
    let keys: [String]
    var highlighted: Bool = false

    var body: some View {
        HStack(spacing: 3) {
            ForEach(Array(keys.enumerated()), id: \.offset) { _, key in
                Text(key)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(highlighted ? Color.primary : Color.secondary)
                    .frame(minWidth: 19, minHeight: 19)
                    .padding(.horizontal, key.count > 1 ? 4 : 2)
                    .background(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .fill(Color.primary.opacity(highlighted ? 0.14 : 0.08))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 4.5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(highlighted ? 0.2 : 0.1), lineWidth: 0.75)
                    )
            }
        }
    }
}

// MARK: - ⌘K Floating Actions Popover

struct HistoryActionsMenuView: View {
    let itemTitle: String
    let actions: [HistoryActionItem]
    @Binding var query: String
    @Binding var selectedIndex: Int
    let onExecute: (HistoryActionItem) -> Void
    let onDismiss: () -> Void

    @FocusState private var filterFocused: Bool
    @State private var hoveredID: HistoryActionID?

    private var filteredActions: [HistoryActionItem] {
        HistoryActionCatalog.filter(actions, query: query)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(itemTitle)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .padding(.horizontal, 12)
                .padding(.top, 10)
                .padding(.bottom, 6)

            if filteredActions.isEmpty {
                Text("No matching actions")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 22)
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(spacing: 2) {
                            ForEach(Array(filteredActions.enumerated()), id: \.element.id) { idx, action in
                                if idx > 0 && filteredActions[idx - 1].section != action.section {
                                    Divider()
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                }
                                actionRow(action, index: idx)
                                    .id(action.id)
                            }
                        }
                        .padding(.horizontal, 6)
                        .padding(.bottom, 6)
                    }
                    .frame(maxHeight: 270)
                    .onChange(of: selectedIndex) { _, newIndex in
                        if filteredActions.indices.contains(newIndex) {
                            withAnimation(.easeOut(duration: 0.08)) {
                                proxy.scrollTo(filteredActions[newIndex].id, anchor: .center)
                            }
                        }
                    }
                }
            }

            Divider()

            HStack(spacing: 6) {
                TextField("Search for actions…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
                    .focused($filterFocused)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
        }
        .frame(width: 312)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.16), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.32), radius: 22, y: 10)
        .onAppear {
            DispatchQueue.main.async { filterFocused = true }
        }
        .onChange(of: query) { _, _ in
            selectedIndex = 0
        }
        .onChange(of: filteredActions.count) { _, newCount in
            if newCount == 0 {
                selectedIndex = 0
            } else if selectedIndex >= newCount {
                selectedIndex = newCount - 1
            }
        }
    }

    private func actionRow(_ action: HistoryActionItem, index: Int) -> some View {
        let isSelected = index == selectedIndex
        let isHovered = hoveredID == action.id
        return Button {
            guard !action.isDisabled else { return }
            onExecute(action)
        } label: {
            HStack(spacing: 9) {
                Image(systemName: action.systemImage)
                    .font(.system(size: 13))
                    .foregroundStyle(
                        action.isDestructive
                            ? Color.red
                            : (isSelected ? Color.primary : Color.secondary)
                    )
                    .frame(width: 18)

                Text(action.title)
                    .font(.system(size: 13, weight: isSelected ? .medium : .regular))
                    .foregroundStyle(action.isDestructive ? Color.red : Color.primary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                if !action.shortcutKeys.isEmpty {
                    KeycapBadgeView(keys: action.shortcutKeys, highlighted: isSelected)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6.5)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.primary.opacity(0.12)
                            : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                    )
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(action.isDisabled)
        .opacity(action.isDisabled ? 0.45 : 1)
        .onHover { hovering in
            hoveredID = hovering ? action.id : (hoveredID == action.id ? nil : hoveredID)
            if hovering {
                selectedIndex = index
            }
        }
    }
}
