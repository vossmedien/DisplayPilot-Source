import SwiftUI

extension ClipboardShelfCard {
    @ViewBuilder
    var contextMenu: some View {
        if !cell.item.isSnippet {
            Button {
                store.beginRenaming(itemID: cell.id)
            } label: {
                Label(L10n.string("clipboard.itemName.rename", "Umbenennen …"), systemImage: "pencil")
            }
        }
        Button {
            store.openPreview(itemID: cell.id)
        } label: {
            Label(L10n.string("clipboard.shelf.preview.open", "Vorschau öffnen"), systemImage: "eye")
        }
        Button {
            store.commit(itemID: cell.id)
        } label: {
            Label(L10n.string("clipboard.shelf.action.paste", "Einfügen"), systemImage: "arrow.down.doc")
        }
        Button {
            store.commit(itemID: cell.id, copyOnly: true)
        } label: {
            Label(L10n.string("clipboard.library.item.copy", "Kopieren"), systemImage: "doc.on.doc")
        }
        Button {
            store.commit(itemID: cell.id, asPlainText: true, copyOnly: true)
        } label: {
            Label(L10n.string("clipboard.library.item.copyPlain", "Als reinen Text kopieren"), systemImage: "textformat")
        }
        if ClipboardSourceURL.url(cell.item.sourceWebURL) != nil {
            Button(L10n.string("clipboard.source.openWebsite", "Quellwebsite öffnen")) {
                store.openSourceWebsite(itemID: cell.id)
            }
        }
        if !cell.item.isProtected {
            if cell.item.kind == .image {
                Button {
                    store.openImageWorkflow(itemID: cell.id, pinsDirectly: true)
                } label: {
                    Label(L10n.string("image.reference.pin", "Als Referenz anheften"), systemImage: "pin.square")
                }
                Button {
                    store.openImageWorkflow(itemID: cell.id, pinsDirectly: false)
                } label: {
                    Label(L10n.string("image.actions.open", "Bildaktionen öffnen"), systemImage: "wand.and.stars")
                }
            }
            Divider()
            if !cell.item.isSnippet {
                Button {
                    store.toggleSequenceSelection(itemID: cell.id)
                } label: {
                    Label(sequenceAccessibilityActionTitle, systemImage: "list.number")
                }
                Button {
                    store.togglePinned(itemID: cell.id)
                } label: {
                    Label(
                        cell.item.isPinned
                            ? L10n.string("clipboard.library.item.unpin", "Nicht mehr anheften")
                            : L10n.string("clipboard.library.item.pin", "Anheften"),
                        systemImage: cell.item.isPinned ? "pin.slash" : "pin"
                    )
                }
            }
            ClipboardOrganizationMenu(
                model: ClipboardOrganizationMenuModel.make(
                    hasCollections: !store.collections.isEmpty,
                    isProtectedEntry: false
                ),
                collections: store.collections,
                isAssigned: { store.hasCollection($0, itemID: cell.id) },
                toggleCollection: { store.toggleCollection($0, itemID: cell.id) },
                moveToProtectedArea: {
                    store.moveSelectionToProtectedArea(itemIDs: store.contextItemIDs(for: cell.id))
                },
                moveToHistory: {}
            )
            if !cell.item.isSnippet {
                if store.isCleanURLFeatureEnabled {
                    Button {
                        store.previewCleanURL(itemID: cell.id)
                    } label: {
                        Label(L10n.string("clipboard.cleanURL.action", "Clean URL …"), systemImage: "link.badge.plus")
                    }
                }
                Button {
                    store.saveAsSnippet(itemID: cell.id)
                } label: {
                    Label(L10n.string("clipboard.shelf.saveSnippet", "Als Snippet sichern"), systemImage: "text.badge.plus")
                }
                Menu {
                    ForEach(store.availableTransformationChoices) { choice in
                        Button(choice.localizedTitle) {
                            store.copyTransformed(choice.operation, itemID: cell.id)
                        }
                    }
                } label: {
                    Label(L10n.string("clipboard.transform.action", "Transformieren und kopieren"), systemImage: "wand.and.stars")
                }
                if !store.enabledCustomScripts.isEmpty {
                    Menu {
                        ForEach(store.enabledCustomScripts) { script in
                            Button {
                                store.runCustomScript(script.id, itemID: cell.id)
                            } label: {
                                Label(script.name, systemImage: script.language.systemImage)
                            }
                        }
                    } label: {
                        Label(
                            L10n.string("clipboard.script.action", "Eigenes Skript ausführen"),
                            systemImage: "chevron.left.forwardslash.chevron.right"
                        )
                    }
                }
            }
            if cell.item.kind == .files {
                Button {
                    store.revealSourceFile(itemID: cell.id)
                } label: {
                    Label(L10n.string("clipboard.shelf.revealFile", "Im Finder zeigen"), systemImage: "finder")
                }
            }
        } else {
            Divider()
            ClipboardOrganizationMenu(
                model: ClipboardOrganizationMenuModel.make(
                    hasCollections: false,
                    isProtectedEntry: true
                ),
                collections: [],
                isAssigned: { _ in false },
                toggleCollection: { _ in },
                moveToProtectedArea: {},
                moveToHistory: { store.moveToHistory(recordIDs: store.contextItemIDs(for: cell.id)) }
            )
        }
        Divider()
        Button {
            store.toggleDeletionSelection(itemID: cell.id)
        } label: {
            Label(L10n.string("common.select", "Auswählen"), systemImage: "checkmark.circle")
        }
        Button(role: .destructive) {
            store.delete(itemID: cell.id)
        } label: {
            Label(L10n.string("common.delete", "Löschen"), systemImage: "trash")
        }
    }
}

struct ClipboardShelfConditionalAccessibilityAction: ViewModifier {
    let isEnabled: Bool
    let title: String
    let action: () -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if isEnabled {
            content.accessibilityAction(named: title) { action() }
        } else {
            content
        }
    }
}
