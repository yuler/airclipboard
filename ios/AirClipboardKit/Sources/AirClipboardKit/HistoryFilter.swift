import Foundation

public enum HistoryFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case starred
    case archived

    public var id: String { rawValue }

    private func matches(_ item: ClipboardHistoryItem) -> Bool {
        switch self {
        case .all: !item.isArchived
        case .starred: item.isStarred
        case .archived: item.isArchived
        }
    }

    public func results(in history: [ClipboardHistoryItem], query: String) -> [ClipboardHistoryItem] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return history.filter { item in
            matches(item) && (term.isEmpty || item.text.localizedCaseInsensitiveContains(term)
                || item.filename?.localizedCaseInsensitiveContains(term) == true
                || item.deviceName?.localizedCaseInsensitiveContains(term) == true)
        }
    }
}
