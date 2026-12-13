import AppKit
import SwiftUI

struct ClipboardLibraryItemCard: View {
    let item: ClipboardShelfPresentationItem
    let rawItem: ClipboardItem?
    let collections: [ClipboardCollection]
    let isSelected: Bool
    @ObservedObject var store: ClipboardLibraryStore
    @ObservedObject var syncStore: ClipboardSyncStore
    let requestDelete: () -> Void
    @State private var isHovered = false
    @State private var previewState: ClipboardLibraryVisualPreviewState = .loading

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                ClipboardLibrarySourceIcon(item: item)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(2)
                    HStack(spacing: 4) {
                        Text(item.sourceApplicationName
                             ?? L10n.string("clipboard.source.unknown", "Unbekannte App"))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if item.sourceApplicationName != nil,
                           !item.sourceConfidence.isVerifiedForPresentation {
                            Image(systemName: "questionmark.circle")
                                .help(item.sourceConfidence.localizedPresentationDetail)
                        }
                        Text("•")
                        Text(item.copiedAt, style: .relative)
                            .lineLimit(1)
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: item.kind.systemImage)
                    .foregroundStyle(.secondary)
                    .help(item.kind.localizedTitle)
            }

            ClipboardSourceURLButton(sourceURL: item.sourceWebURL) {
                store.openSourceWebsite(itemID: item.id)
            }

            ClipboardLibraryItemPreview(item: item, previewState: previewState)

            if item.sourceProjectName != nil || item.sourceWorkspaceName != nil || item.sourceDisplayName != nil {
                HStack(spacing: 6) {
                    if let project = item.sourceProjectName {
                        contextBadge(project, systemImage: "folder.badge.gearshape")
                    }
                    if let workspace = item.sourceWorkspaceName {
                        contextBadge(workspace, systemImage: "rectangle.connected.to.line.below")
                    }
                    if let display = item.sourceDisplayName {
                        contextBadge(display, systemImage: "display")
                    }
                    Spacer(minLength: 0)
                }
            }

            HStack(spacing: 8) {
                ClipboardContentMetricsView(kind: item.kind, metrics: item.contentMetrics)
                    .layoutPriority(2)
                Spacer(minLength: 4)
                Button { Task { await store.togglePinned(itemID: item.id) } } label: {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .frame(width: 28, height: 26)
                }
                .buttonStyle(.plain)
                .foregroundStyle(item.isPinned ? Color.accentColor : Color.secondary)
                .help(item.isPinned
                    ? L10n.string("clipboard.library.item.unpin", "Lösen")
                    : L10n.string("clipboard.library.item.pin", "Anheften"))
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, minHeight: 172, alignment: .topLeading)
        .background(cardBackground, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(
                    isSelected ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.55),
                    lineWidth: isSelected ? 2 : 1
                )
        }
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onDrag {
            ClipboardDragPayload.entries(dragPayload).makeItemProvider()
        } preview: {
            Label(
                L10n.string("clipboard.shelf.drag.help", "In einen Ordner ziehen"),
                systemImage: "folder.badge.plus"
            )
            .padding(8)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 7))
            .onDisappear { ClipboardDragPayload.finishSession() }
        }
        .onTapGesture {
            store.toggleSelection(
                id: item.id,
                extending: NSEvent.modifierFlags.contains(.command)
            )
        }
        .onHover { isHovered = $0 }
        .task(id: item.id) {
            previewState = .loading
            guard let rawItem, item.visualPreviewKind != nil else { return }
            let image = await store.previewImage(for: rawItem)
            guard !Task.isCancelled else { return }
            previewState = image.map(ClipboardLibraryVisualPreviewState.image) ?? .unavailable
        }
        .onDisappear {
            store.cancelPreview(for: item.id)
        }
        .contextMenu {
            Button(L10n.string("clipboard.itemName.rename", "Umbenennen …")) {
                store.beginRenaming(itemID: item.id)
            }
            Divider()
            Button(L10n.string("clipboard.library.item.copy", "Kopieren")) {
                Task { await store.copyItem(id: item.id) }
            }
            Button(L10n.string("clipboard.library.item.copyPlain", "Als reinen Text kopieren")) {
                Task { await store.copyItem(id: item.id, asPlainText: true) }
            }
            Menu(L10n.string("clipboard.transform.action", "Transformieren und kopieren")) {
                ForEach(store.availableTransformationChoices) { choice in
                    Button(choice.localizedTitle) {
                        Task { await store.copyTransformed(choice.operation, itemIDs: [item.id]) }
                    }
                }
            }
            if !store.enabledCustomScripts.isEmpty {
                Menu(L10n.string("clipboard.script.action", "Eigenes Skript ausführen")) {
                    ForEach(store.enabledCustomScripts) { script in
                        Button {
                            Task { await store.runCustomScript(script.id, itemIDs: [item.id]) }
                        } label: {
                            Label(script.name, systemImage: script.language.systemImage)
                        }
                    }
                }
            }
            Button(L10n.string("clipboard.stack.add", "Zum Stack hinzufügen")) {
                Task { await store.appendToStack(itemID: item.id) }
            }
            Divider()
            Button {
                Task { await store.togglePinned(itemID: item.id) }
            } label: {
                Label(
                    item.isPinned
                        ? L10n.string("clipboard.library.item.unpin", "Nicht mehr anheften")
                        : L10n.string("clipboard.library.item.pin", "Anheften"),
                    systemImage: item.isPinned ? "pin.slash" : "pin"
                )
            }
            ClipboardOrganizationMenu(
                model: ClipboardOrganizationMenuModel.make(
                    hasCollections: !collections.isEmpty,
                    isProtectedEntry: false
                ),
                collections: collections,
                isAssigned: { rawItem?.collectionIDs.contains($0) == true },
                toggleCollection: { collectionID in
                    Task { await store.toggleCollection(collectionID, for: item.id) }
                },
                moveToProtectedArea: {
                    Task { await store.moveToProtectedArea(itemIDs: store.selectionItemIDs(for: item.id)) }
                },
                moveToHistory: {}
            )
            if collections.isEmpty {
                Text(L10n.string("clipboard.library.collections.empty", "Keine Sammlungen"))
            }
            if !syncStore.devices.isEmpty {
                Menu(L10n.string("clipboard.sync.send", "An Mac senden")) {
                    ForEach(syncStore.devices) { device in
                        Button(device.alias) {
                            Task { await store.sendItem(id: item.id, to: device, using: syncStore) }
                        }
                    }
                }
            }
            Divider()
            Button(L10n.string("common.delete", "Löschen"), role: .destructive, action: requestDelete)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(item.title), \(item.previewText)")
    }
    private var dragPayload: ClipboardLibraryDragPayload {
        let itemIDs: [String]
        if isSelected {
            itemIDs = store.items.map(\.id).filter(store.selectedItemIDs.contains)
        } else {
            itemIDs = [item.id]
        }
        let sourceCollectionID: String? = if case .collection(let id) = store.selection { id } else { nil }
        return ClipboardLibraryDragPayload(itemIDs: itemIDs, sourceCollectionID: sourceCollectionID)
    }

    private func contextBadge(_ title: String, systemImage: String) -> some View {
        Label(title, systemImage: systemImage)
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .padding(.horizontal, 6)
            .frame(height: 20)
            .background(.quaternary, in: Capsule())
            .help(title)
    }
    private var cardBackground: Color {
        if isSelected { return Color.accentColor.opacity(0.08) }
        if isHovered { return Color.primary.opacity(0.055) }
        return Color(nsColor: .controlBackgroundColor).opacity(0.72)
    }
}
