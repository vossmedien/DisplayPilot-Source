import SwiftUI

struct ClipboardLibraryContent: View {
    @ObservedObject var store: ClipboardLibraryStore
    @ObservedObject var syncStore: ClipboardSyncStore
    @Binding var editingSnippet: ClipboardSnippet?
    @Binding var deleteRequest: ClipboardLibraryDeleteRequest?

    var body: some View {
        VStack(spacing: 0) {
            if let error = store.errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.red)
                    Text(error).lineLimit(2)
                    Spacer()
                    Button { store.dismissError() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .help(L10n.string("common.close", "Schließen"))
                }
                .font(.caption)
                .padding(.horizontal, 12)
                .frame(minHeight: 36)
                .background(Color.red.opacity(0.08))
                Divider()
            }

            if !store.selectedItemIDs.isEmpty {
                selectionBar
                Divider()
            }

            switch store.loadState {
            case .loading:
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed:
                unavailableState
            case .empty:
                emptyState
            case .disabled:
                EmptyView()
            case .ready:
                if store.selection == .snippets {
                    snippetList
                } else {
                    itemGrid
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var itemGrid: some View {
        ScrollView {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 280, maximum: 560), spacing: 10)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(store.items) { item in
                    ClipboardLibraryItemCard(
                        item: item,
                        rawItem: store.rawItemsByID[item.id],
                        collections: store.collections,
                        isSelected: store.selectedItemIDs.contains(item.id),
                        store: store,
                        syncStore: syncStore,
                        requestDelete: {
                            store.selectedItemIDs = [item.id]
                            deleteRequest = .items(1)
                        }
                    )
                }
            }
            .padding(12)
        }
    }

    private var snippetList: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(filteredSnippets) { snippet in
                    ClipboardSnippetRow(
                        snippet: snippet,
                        collections: store.collections,
                        copy: { Task { await store.copySnippet(snippet) } },
                        edit: { editingSnippet = snippet },
                        delete: { deleteRequest = .snippet(snippet) }
                    )
                }
            }
            .padding(12)
        }
    }

    private var filteredSnippets: [ClipboardSnippet] {
        let query = store.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return store.snippets }
        return store.snippets.filter {
            $0.name.localizedCaseInsensitiveContains(query)
                || $0.template.localizedCaseInsensitiveContains(query)
                || ($0.keyword?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    private var selectionBar: some View {
        HStack(spacing: 8) {
            Text(L10n.format(
                "clipboard.library.selection.count",
                "%d ausgewählt",
                store.selectedItemIDs.count
            ))
            .font(.caption.weight(.medium))
            Spacer()
            Button {
                deleteRequest = .items(store.selectedItemIDs.count)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .help(L10n.string("clipboard.library.selection.delete", "Ausgewählte Einträge löschen"))
            Menu {
                ForEach(store.availableTransformationChoices) { choice in
                    Button {
                        Task { await store.copyTransformed(choice.operation) }
                    } label: {
                        Label(choice.localizedTitle, systemImage: choice.systemImage)
                    }
                }
            } label: {
                Image(systemName: "wand.and.stars")
            }
            .menuStyle(.borderlessButton)
            .help(L10n.string("clipboard.transform.action", "Transformieren und kopieren"))
            Menu {
                Button {
                    Task { await store.createStack(direction: .firstInFirstOut) }
                } label: {
                    Label(L10n.string("clipboard.stack.fifo", "In Auswahlreihenfolge"), systemImage: "arrow.right")
                }
                Button {
                    Task { await store.createStack(direction: .lastInFirstOut) }
                } label: {
                    Label(L10n.string("clipboard.stack.lifo", "Umgekehrte Reihenfolge"), systemImage: "arrow.left")
                }
            } label: {
                Image(systemName: "square.stack.3d.up.badge.plus")
            }
            .menuStyle(.borderlessButton)
            .help(L10n.string("clipboard.stack.create", "Stack aus Auswahl erstellen"))
            Button { store.selectedItemIDs.removeAll() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help(L10n.string("clipboard.library.selection.clear", "Auswahl aufheben"))
        }
        .padding(.horizontal, 12)
        .frame(height: 36)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label(emptyTitle, systemImage: emptySystemImage)
        } description: {
            Text(emptyDetail)
        } actions: {
            if store.selection == .snippets {
                Button(L10n.string("clipboard.library.newSnippet", "Neues Snippet")) {
                    editingSnippet = ClipboardSnippet(name: "", template: "")
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var unavailableState: some View {
        ContentUnavailableView {
            Label(
                L10n.string("clipboard.library.failed.title", "Bibliothek nicht verfügbar"),
                systemImage: "exclamationmark.triangle"
            )
        } actions: {
            Button(L10n.string("common.retry", "Erneut versuchen")) { store.reload() }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyTitle: String {
        switch store.selection {
        case .history: L10n.string("clipboard.library.empty.history", "Noch keine Einträge")
        case .pinned: L10n.string("clipboard.library.empty.pinned", "Nichts angeheftet")
        case .classification, .sourceApplication, .display, .workspace, .project:
            L10n.string("clipboard.library.empty.category", "Keine passenden Einträge")
        case .collection: L10n.string("clipboard.library.empty.collection", "Die Sammlung ist leer")
        case .smartCollection: L10n.string("clipboard.library.empty.smartCollection", "Keine Regel-Treffer")
        case .stack: L10n.string("clipboard.library.empty.stack", "Der Stack ist leer")
        case .snippets: L10n.string("clipboard.library.empty.snippets", "Noch keine Snippets")
        }
    }

    private var emptyDetail: String {
        switch store.selection {
        case .history:
            L10n.string("clipboard.library.empty.history.detail", "Neue Kopien erscheinen automatisch hier.")
        case .snippets:
            L10n.string("clipboard.library.empty.snippets.detail", "Lege wiederverwendbare Texte für den Schnellzugriff an.")
        default:
            L10n.string("clipboard.library.empty.filtered.detail", "Passe Suche oder Auswahl an.")
        }
    }

    private var emptySystemImage: String {
        switch store.selection {
        case .history: "doc.on.clipboard"
        case .pinned: "pin"
        case .classification: "line.3.horizontal.decrease.circle"
        case .sourceApplication: "app"
        case .display: "display"
        case .workspace: "rectangle.connected.to.line.below"
        case .project: "folder.badge.gearshape"
        case .collection: "folder"
        case .smartCollection: "folder.badge.gearshape"
        case .stack: "square.stack.3d.up"
        case .snippets: "text.quote"
        }
    }
}
