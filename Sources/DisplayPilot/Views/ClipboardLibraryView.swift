import AppKit
import SwiftUI

struct ClipboardLibraryView: View {
    @ObservedObject var store: ClipboardLibraryStore
    @ObservedObject var syncStore: ClipboardSyncStore
    @State private var editingCollection: ClipboardCollection?
    @State private var editingSmartCollection: SmartCollectionRule?
    @State private var editingSnippet: ClipboardSnippet?
    @State private var deleteRequest: ClipboardLibraryDeleteRequest?

    var body: some View {
        VStack(spacing: 0) {
            ClipboardLibraryToolbar(
                store: store,
                onNewCollection: { editingCollection = ClipboardCollection(name: "") },
                onNewSmartCollection: { editingSmartCollection = SmartCollectionRule(name: "") },
                onNewSnippet: { editingSnippet = ClipboardSnippet(name: "", template: "") },
                onImport: chooseImportFile,
                onExport: chooseExportFile
            )
            Divider()
            if store.loadState == .disabled {
                disabledState
            } else {
                HStack(spacing: 0) {
                    ClipboardLibrarySidebar(
                        store: store,
                        editingCollection: $editingCollection,
                        editingSmartCollection: $editingSmartCollection,
                        deleteRequest: $deleteRequest
                    )
                    Divider()
                    ClipboardLibraryContent(
                        store: store,
                        syncStore: syncStore,
                        editingSnippet: $editingSnippet,
                        deleteRequest: $deleteRequest
                    )
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 520, maxHeight: 620, alignment: .top)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .stroke(.separator.opacity(0.6), lineWidth: 1)
        }
        .overlay(alignment: .bottom) { notice }
        .background(ClipboardItemNameShortcut(isEnabled: store.selectedItemIDs.count == 1) {
            if let id = store.selectedItemIDs.first { store.beginRenaming(itemID: id) }
        })
        .sheet(item: $store.pendingItemName) { request in
            ClipboardItemNameEditor(request: request) { try await store.saveName(request, value: $0) }
        }
        .sheet(item: $editingCollection) { value in
            ClipboardCollectionEditor(collection: value) { updated in
                Task { await store.saveCollection(updated) }
            }
        }
        .sheet(item: $editingSmartCollection) { value in
            ClipboardSmartCollectionEditor(
                collection: value,
                sourceApplications: store.sourceApplications,
                displays: store.sourceDisplays,
                workspaces: store.availableWorkspaceContexts,
                projects: store.sourceProjects
            ) { updated in
                Task { await store.saveSmartCollection(updated) }
            }
        }
        .sheet(item: $editingSnippet) { value in
            ClipboardSnippetEditor(snippet: value, collections: store.collections) { updated in
                Task { await store.saveSnippet(updated) }
            }
        }
        .sheet(item: $store.pendingSnippetPrompt) { request in
            ClipboardSnippetPromptEditor(
                request: request,
                cancel: { store.cancelSnippetPrompt(id: request.id) },
                submit: { completed in Task { await store.completeSnippetPrompt(completed) } }
            )
        }
        .confirmationDialog(
            deleteRequest?.title ?? "",
            isPresented: Binding(
                get: { deleteRequest != nil },
                set: { if !$0 { deleteRequest = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.string("common.delete", "Löschen"), role: .destructive) {
                performDelete()
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) { deleteRequest = nil }
        }
    }

    private var disabledState: some View {
        ContentUnavailableView {
            Label(
                L10n.string("clipboard.library.disabled.title", "Zwischenablageverlauf ist aus"),
                systemImage: "hand.raised"
            )
        } description: {
            Text(L10n.string(
                "clipboard.library.disabled.detail",
                "Aktiviere den lokalen, verschlüsselten Verlauf unter Einstellungen."
            ))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var notice: some View {
        if let notice = store.notice {
            Label(notice.localizedTitle, systemImage: notice.systemImage)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(.ultraThickMaterial, in: Capsule())
                .padding(12)
        }
    }

    private func performDelete() {
        guard let request = deleteRequest else { return }
        deleteRequest = nil
        Task {
            switch request {
            case .collection(let value): await store.deleteCollection(value)
            case .smartCollection(let value): await store.deleteSmartCollection(value)
            case .snippet(let value): await store.deleteSnippet(value)
            case .items: await store.deleteSelectedItems()
            }
        }
    }

    private func chooseImportFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.data]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await store.importLibrary(from: url) }
    }

    private func chooseExportFile() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "DisplayPilot-Library.displaypilot-clipboard"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { await store.exportLibrary(to: url) }
    }

}

enum ClipboardLibraryDeleteRequest: Identifiable {
    case collection(ClipboardCollection)
    case smartCollection(SmartCollectionRule)
    case snippet(ClipboardSnippet)
    case items(Int)

    var id: String {
        switch self {
        case .collection(let value): "collection-\(value.id)"
        case .smartCollection(let value): "smart-\(value.id)"
        case .snippet(let value): "snippet-\(value.id)"
        case .items(let count): "items-\(count)"
        }
    }

    var title: String {
        switch self {
        case .collection(let value):
            "\(value.name)\n\(L10n.string("clipboard.library.delete.collection.question", "Sammlung löschen?"))"
        case .smartCollection(let value):
            "\(value.name)\n\(L10n.string("clipboard.library.delete.smartCollection.question", "Intelligente Sammlung löschen?"))"
        case .snippet(let value):
            "\(value.name)\n\(L10n.string("clipboard.library.delete.snippet.question", "Snippet löschen?"))"
        case .items(let count):
            L10n.plural(
                "clipboard.library.delete.items",
                count: count,
                zero: "Keine Einträge löschen?",
                one: "Einen ausgewählten Eintrag löschen?",
                other: "%d ausgewählte Einträge löschen?"
            )
        }
    }
}
