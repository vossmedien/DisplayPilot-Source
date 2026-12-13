import SwiftUI

struct ClipboardLibraryToolbar: View {
    @ObservedObject var store: ClipboardLibraryStore
    let onNewCollection: () -> Void
    let onNewSmartCollection: () -> Void
    let onNewSnippet: () -> Void
    let onImport: () -> Void
    let onExport: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(
                L10n.string("clipboard.library.search", "Verlauf und Snippets durchsuchen"),
                text: Binding(
                    get: { store.searchText },
                    set: { value in store.updateSearch(value) }
                )
            )
            .textFieldStyle(.plain)

            if !store.searchText.isEmpty {
                Button { store.updateSearch("") } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help(L10n.string("clipboard.library.search.clear", "Suche löschen"))
            }

            Button(L10n.string("clipboard.library.openShelf", "Schnellzugriff öffnen")) {
                let result = DisplayPilotActionRuntime.shared.execute(.showClipboardShelf)
                store.errorMessage = result.succeeded ? nil : result.message
            }
            .disabled(!store.isEnabled || store.isSessionSecuritySuspended)
            .accessibilityIdentifier("clipboard-library-open-shelf")

            Divider().frame(height: 20)
            Menu {
                Button {
                    onNewCollection()
                } label: {
                    Label(L10n.string("clipboard.library.newCollection", "Neue Sammlung"), systemImage: "folder.badge.plus")
                }
                Button {
                    onNewSmartCollection()
                } label: {
                    Label(L10n.string("clipboard.library.newSmartCollection", "Neue intelligente Sammlung"), systemImage: "folder.badge.gearshape")
                }
                Button {
                    onNewSnippet()
                } label: {
                    Label(L10n.string("clipboard.library.newSnippet", "Neues Snippet"), systemImage: "text.badge.plus")
                }
            } label: {
                Image(systemName: "plus")
            }
            .menuStyle(.borderlessButton)
            .help(L10n.string("clipboard.library.create", "Erstellen"))

            Button(action: onImport) { Image(systemName: "square.and.arrow.down") }
                .buttonStyle(.borderless)
                .help(L10n.string("clipboard.library.import", "Bibliothek importieren"))
            Button(action: onExport) { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(.borderless)
                .help(L10n.string("clipboard.library.export", "Bibliothek verschlüsselt exportieren"))
            Button { store.reload() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless)
                .help(L10n.string("common.refresh", "Aktualisieren"))
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .disabled(store.isPerformingAction)
    }

}
