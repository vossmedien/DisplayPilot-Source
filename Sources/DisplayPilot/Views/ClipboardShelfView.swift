import SwiftUI

struct ClipboardShelfView: View {
    @ObservedObject var store: ClipboardShelfStore
    @State private var editingCollection: ClipboardCollection?
    @State private var deletingCollection: ClipboardCollection?
    @State private var acceptsFileDrop = false

    var body: some View {
        VStack(spacing: 0) {
            ClipboardShelfHeader(store: store)
                .accessibilityHidden(store.previewedItemID != nil)
            Divider().opacity(0.45)
            ClipboardShelfScopeBar(
                store: store,
                editCollection: { editingCollection = $0 },
                deleteCollection: { deletingCollection = $0 }
            )
                .accessibilityHidden(store.previewedItemID != nil)
            Divider().opacity(0.32)
            ClipboardShelfContent(store: store)
                .accessibilityHidden(store.previewedItemID != nil)
        }
        // The panel owns its height. A wrapped authentication error must not
        // raise NSHostingView's minimum window height during content measurement.
        .frame(height: ClipboardShelfMetrics.panelHeight(for: store.settings.overlayStyle))
        .displayPilotAccessibleSurface(cornerRadius: 12)
        .overlay {
            if let cell = store.previewedCell {
                GeometryReader { geometry in
                    ZStack {
                        Color.black.opacity(0.3)
                            .contentShape(Rectangle())
                            .onTapGesture { store.closePreview() }

                        ClipboardShelfPreviewOverlay(cell: cell, store: store)
                            .frame(
                                width: min(max(geometry.size.width - 32, 1), 820),
                                height: max(geometry.size.height - 24, 1)
                            )
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            ClipboardShelfNoticeView(notice: store.notice)
                .padding(.bottom, 10)
        }
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            if acceptsFileDrop {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Color.accentColor, lineWidth: 2)
                    .overlay {
                        Label(L10n.string("project.asset.title", "Dateien ablegen"), systemImage: "tray.and.arrow.down")
                            .padding(16).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
                    }.allowsHitTesting(false)
            }
        }
        .onDrop(of: ImageDropLoader.acceptedTypes, isTargeted: $acceptsFileDrop) {
            ProjectAssetPanelCoordinator.shared.receive($0)
        }
        .sheet(item: $store.pendingSnippetPrompt) { request in
            ClipboardSnippetPromptEditor(
                request: request,
                submitTitle: L10n.string("clipboard.snippet.prompt.paste", "Rendern und einsetzen"),
                cancel: { store.cancelSnippetPrompt(id: request.id) },
                submit: { store.completeSnippetPrompt($0) }
            )
        }
        .sheet(item: $store.pendingItemName) { request in
            ClipboardItemNameEditor(request: request) { try await store.saveName(request, value: $0) }
        }
        .sheet(item: $store.pendingSnippetDraft) { snippet in
            ClipboardSnippetEditor(snippet: snippet, collections: store.collections) { store.saveSnippetDraft($0) }
        }
        .sheet(item: $editingCollection) { collection in
            ClipboardCollectionEditor(collection: collection) { updated in
                Task { await store.saveCollection(updated) }
            }
        }
        .confirmationDialog(
            deletingCollectionTitle,
            isPresented: Binding(
                get: { deletingCollection != nil },
                set: { if !$0 { deletingCollection = nil } }
            ),
            titleVisibility: .visible
        ) {
            Button(L10n.string("common.delete", "Löschen"), role: .destructive) {
                guard let collection = deletingCollection else { return }
                deletingCollection = nil
                Task { await store.deleteCollection(collection) }
            }
            Button(L10n.string("common.cancel", "Abbrechen"), role: .cancel) {
                deletingCollection = nil
            }
        }
    }

    private var deletingCollectionTitle: String {
        guard let deletingCollection else { return "" }
        let question = L10n.string(
            "clipboard.library.delete.collection.question",
            "Sammlung löschen?"
        )
        return deletingCollection.name + "\n" + question
    }
}

private struct ClipboardShelfHeader: View {
    @ObservedObject var store: ClipboardShelfStore

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                ClipboardShelfSearchField(
                    text: Binding(
                        get: { store.searchText },
                        set: { store.replaceSearch(with: $0) }
                    ),
                    placeholder: L10n.format(
                        "clipboard.shelf.searchScope",
                        "%@ durchsuchen",
                        store.selectedScopeOption.title
                    ),
                    focusRequest: store.searchFocusRequest
                )
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Spacer(minLength: 0)
                if !store.searchText.isEmpty {
                    Button { store.clearSearch() } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .help(L10n.string("clipboard.shelf.clearSearch", "Suche leeren"))
                    .accessibilityLabel(L10n.string("clipboard.shelf.clearSearch", "Suche leeren"))
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 34)
            .background(.black.opacity(0.18), in: RoundedRectangle(cornerRadius: 7, style: .continuous))

            if store.isPasting || store.isPerformingAction { ProgressView().controlSize(.small) }

            if store.hasSequenceSelection {
                HStack(spacing: 7) {
                    Image(systemName: "list.number")
                    Text(L10n.format(
                        "clipboard.shelf.sequence.status",
                        "%d in Reihenfolge · ↩ startet",
                        store.sequenceSelectionItemIDs.count
                    ))
                        .lineLimit(1)
                    Button { store.clearSequenceSelection() } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .help(L10n.string(
                        "clipboard.shelf.sequence.clear",
                        "Auswahlreihenfolge verwerfen"
                    ))
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .padding(.horizontal, 9)
                .frame(height: 28)
                .background(Color.accentColor.opacity(0.16), in: Capsule())
                .accessibilityElement(children: .combine)
            }

            Button { store.openSettings() } label: {
                Image(systemName: "gearshape")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(L10n.string("clipboard.shelf.settings.help", "DisplayPilot-Einstellungen öffnen"))
            .accessibilityLabel(L10n.string(
                "clipboard.shelf.settings.help",
                "DisplayPilot-Einstellungen öffnen"
            ))

            Button { store.hide() } label: {
                Image(systemName: "xmark")
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help(L10n.string("common.close", "Schließen"))
            .accessibilityLabel(L10n.string("common.close", "Schließen"))
        }
        .padding(.horizontal, 14)
        .frame(height: ClipboardShelfMetrics.headerHeight)
    }

}
