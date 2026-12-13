import SwiftUI

struct ClipboardShelfEntryDragSourceModifier: ViewModifier {
    let payload: ClipboardLibraryDragPayload?
    let onDragSessionChange: (Bool) -> Void

    @ViewBuilder
    func body(content: Content) -> some View {
        if let payload {
            content.onDrag {
                ClipboardDragPayload.entries(payload).makeItemProvider()
            } preview: {
                ClipboardShelfDragPreview(
                    title: payload.protectedRecordIDs.isEmpty
                        ? L10n.string("clipboard.shelf.drag.help", "In einen Ordner ziehen")
                        : L10n.string(
                            "clipboard.shelf.drag.toHistory",
                            "In den Verlauf ziehen"
                        ),
                    systemImage: payload.protectedRecordIDs.isEmpty
                        ? "folder.badge.plus"
                        : "tray.and.arrow.up",
                    onDragSessionChange: onDragSessionChange
                )
            }
        } else {
            content
        }
    }
}

struct ClipboardCollectionDragSourceModifier: ViewModifier {
    let collectionID: String

    func body(content: Content) -> some View {
        content.onDrag {
            ClipboardDragPayload.collection(
                ClipboardCollectionDragPayload(collectionID: collectionID)
            ).makeItemProvider()
        } preview: {
            ClipboardShelfDragPreview(
                title: L10n.string(
                    "clipboard.collection.drag.help",
                    "Ordner verschieben"
                ),
                systemImage: "folder",
                onDragSessionChange: { _ in }
            )
        }
    }
}

struct ClipboardShelfDragPreview: View {
    let title: String
    let systemImage: String
    let onDragSessionChange: (Bool) -> Void

    var body: some View {
        Label(title, systemImage: systemImage)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8))
            .onAppear { onDragSessionChange(true) }
            .onDisappear {
                onDragSessionChange(false)
                ClipboardDragPayload.finishSession()
            }
    }
}

struct ClipboardShelfDeletionControls: View {
    @ObservedObject var store: ClipboardShelfStore
    @State private var pendingDeletionIDs: [String] = []
    @FocusState private var focusedControl: Control?

    private enum Control: Hashable { case toggle, delete }

    var body: some View {
        HStack(spacing: 8) {
            Button {
                store.isSelectingForDeletion ? store.clearSequenceSelection() : store.beginDeletionSelection()
            } label: {
                Image(systemName: store.isSelectingForDeletion ? "xmark.circle" : "checkmark.circle")
            }
            .buttonStyle(.borderless)
            .disabled(store.isPerformingAction || (store.cells.isEmpty && !store.isSelectingForDeletion))
            .focused($focusedControl, equals: .toggle)
            .accessibilityIdentifier("clipboard.shelf.selection.toggle")
            .help(selectionTitle)
            .accessibilityLabel(selectionTitle)
            if !store.selectedDeletionItemIDs.isEmpty {
                Button {
                    pendingDeletionIDs = store.selectedDeletionItemIDs
                } label: {
                    Label(L10n.format(
                        "clipboard.library.selection.count", "%d ausgewählt",
                        store.selectedDeletionItemIDs.count
                    ), systemImage: "trash")
                }
                .buttonStyle(.borderless)
                .disabled(store.isPerformingAction)
                .focused($focusedControl, equals: .delete)
                .accessibilityIdentifier("clipboard.shelf.selection.delete")
                .help(L10n.string("clipboard.library.selection.delete", "Ausgewählte Einträge löschen"))
                .accessibilityLabel(L10n.string("clipboard.library.selection.delete", "Ausgewählte Einträge löschen"))
            }
        }
        .onChange(of: focusedControl) { _, control in
            store.deletionControlHasFocus = control != nil
        }
        .onDisappear { store.deletionControlHasFocus = false }
        .confirmationDialog(
            L10n.format("clipboard.library.delete.items", "%d ausgewählte Einträge löschen?", pendingDeletionIDs.count),
            isPresented: Binding(
                get: { !pendingDeletionIDs.isEmpty },
                set: { if !$0 { pendingDeletionIDs = [] } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.string("common.delete", "Löschen"), role: .destructive) {
                store.deleteSelectedItems(pendingDeletionIDs)
                pendingDeletionIDs = []
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {
                pendingDeletionIDs = []
            }
        }
    }

    private var selectionTitle: String {
        store.isSelectingForDeletion
            ? L10n.string("clipboard.library.selection.clear", "Auswahl aufheben")
            : L10n.string("common.select", "Auswählen")
    }
}
