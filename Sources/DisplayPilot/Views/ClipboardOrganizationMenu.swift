import SwiftUI

/// One menu block for every clipboard entry view. Folders and collections are
/// the same `ClipboardCollection`, so the entry offers exactly one collection
/// submenu instead of a duplicate "assign" and "move" pair.
enum ClipboardOrganizationMenuItem: Hashable, Sendable {
    case collections
    case moveToProtectedArea
    case moveToHistory
}

struct ClipboardOrganizationMenuModel: Equatable, Sendable {
    let items: [ClipboardOrganizationMenuItem]

    static func make(
        hasCollections: Bool,
        isProtectedEntry: Bool
    ) -> ClipboardOrganizationMenuModel {
        var items: [ClipboardOrganizationMenuItem] = []
        if isProtectedEntry {
            items.append(.moveToHistory)
        } else {
            if hasCollections { items.append(.collections) }
            items.append(.moveToProtectedArea)
        }
        return ClipboardOrganizationMenuModel(items: items)
    }
}

struct ClipboardOrganizationMenu: View {
    let model: ClipboardOrganizationMenuModel
    let collections: [ClipboardCollection]
    let isAssigned: (String) -> Bool
    let toggleCollection: (String) -> Void
    let moveToProtectedArea: () -> Void
    let moveToHistory: () -> Void

    var body: some View {
        ForEach(model.items, id: \.self) { item in
            switch item {
            case .collections:
                collectionsMenu
            case .moveToProtectedArea:
                Button(action: moveToProtectedArea) {
                    Label(
                        L10n.string(
                            "clipboard.entry.protected.moveIn",
                            "In den geschützten Bereich verschieben"
                        ),
                        systemImage: "lock.shield"
                    )
                }
            case .moveToHistory:
                Button(action: moveToHistory) {
                    Label(
                        L10n.string(
                            "clipboard.entry.protected.moveOut",
                            "In den Verlauf verschieben"
                        ),
                        systemImage: "tray.and.arrow.up"
                    )
                }
            }
        }
    }

    private var collectionsMenu: some View {
        Menu {
            ForEach(collections) { collection in
                Button {
                    toggleCollection(collection.id)
                } label: {
                    Label(
                        collection.name,
                        systemImage: isAssigned(collection.id)
                            ? "checkmark"
                            : (collection.displaySystemImage ?? "folder")
                    )
                }
            }
        } label: {
            Label(
                L10n.string("clipboard.entry.collections", "Sammlungen"),
                systemImage: "folder.badge.plus"
            )
        }
    }
}
