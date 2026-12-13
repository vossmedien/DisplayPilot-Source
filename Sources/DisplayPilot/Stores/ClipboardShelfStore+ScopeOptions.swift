import Foundation

extension ClipboardShelfStore {
    var scopeOptions: [ClipboardShelfScopeOption] {
        var options = [
            ClipboardShelfScopeOption(
                scope: .history,
                title: L10n.string("clipboard.scope.history", "Verlauf"),
                systemImage: "clock.arrow.circlepath"
            ),
            ClipboardShelfScopeOption(
                scope: .pinned,
                title: L10n.string("clipboard.scope.pinned", "Angeheftet"),
                systemImage: "pin.fill"
            )
        ]
        // The protected area is a first-class destination now: entries can be
        // moved in and out by menu or drag, so the scope must always be
        // reachable instead of appearing only after the first detected secret.
        options.append(ClipboardShelfScopeOption(
            scope: .protected,
            title: L10n.string("clipboard.scope.protected", "Geschützte Inhalte"),
            systemImage: "lock.shield.fill"
        ))
        options.append(ClipboardShelfScopeOption(
            scope: .snippets,
            title: L10n.string("clipboard.scope.snippets", "Snippets"),
            systemImage: "text.quote"
        ))
        options += collections.map {
            ClipboardShelfScopeOption(
                scope: .collection($0.id),
                title: $0.name,
                systemImage: $0.displaySystemImage ?? "folder.fill",
                collection: $0
            )
        }
        options += smartCollections.map {
            ClipboardShelfScopeOption(
                scope: .smartCollection($0.id),
                title: $0.name,
                systemImage: "folder.badge.gearshape"
            )
        }
        if activeStack != nil {
            options.append(ClipboardShelfScopeOption(
                scope: .stack,
                title: L10n.string("clipboard.library.stack", "Stack"),
                systemImage: "square.stack.3d.up.fill"
            ))
        }
        return options
    }

    var selectedScopeOption: ClipboardShelfScopeOption {
        scopeOptions.first { $0.scope == scope } ?? scopeOptions[0]
    }
}
