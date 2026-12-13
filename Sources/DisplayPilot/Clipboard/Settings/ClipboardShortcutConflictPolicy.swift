import Foundation

struct ClipboardShortcutRegistrationSource: Equatable, Sendable {
    let id: String
    let title: String
    let shortcut: AppHotKey
}

enum ClipboardShortcutConflictPolicy {
    static func conflictingSources(
        for shelfShortcut: AppHotKey,
        among sources: [ClipboardShortcutRegistrationSource]
    ) -> [ClipboardShortcutRegistrationSource] {
        var uniqueSources: [String: ClipboardShortcutRegistrationSource] = [:]
        for source in sources where source.shortcut == shelfShortcut {
            uniqueSources[source.id] = source
        }

        return uniqueSources.values.sorted {
            let comparison = $0.title.localizedStandardCompare($1.title)
            return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
        }
    }
}
