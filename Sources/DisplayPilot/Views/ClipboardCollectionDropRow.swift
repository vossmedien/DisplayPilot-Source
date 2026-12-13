import AppKit
import SwiftUI

struct ClipboardCollectionDropRow: View {
    let collection: ClipboardCollection
    @ObservedObject var store: ClipboardLibraryStore
    let edit: () -> Void
    let delete: () -> Void
    @State private var isDropTargeted = false
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 6) {
            ClipboardCollectionIconView(collection: collection)
            VStack(alignment: .leading, spacing: 1) {
                Text(collection.name)
                    .lineLimit(1)
                if isDropTargeted {
                    Text(L10n.format(
                        "clipboard.collection.drop.target",
                        "In %@ ablegen",
                        collection.name
                    ))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(collection.displayColor)
                        .lineLimit(1)
                    }
                }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .padding(.horizontal, 7)
        .frame(height: isDropTargeted ? 39 : 29)
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onTapGesture { store.select(.collection(collection.id)) }
        .modifier(ClipboardCollectionDragSourceModifier(collectionID: collection.id))
        .background(background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .scaleEffect(isTargeted ? 1.025 : 1)
        .shadow(color: collection.displayColor.opacity(isTargeted ? 0.24 : 0), radius: 7, y: 2)
        .overlay {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .stroke(collection.displayColor, lineWidth: isTargeted ? 2 : 0)
                .padding(.horizontal, 1)
        }
        .onDrop(
            of: [ClipboardDragPayload.contentType],
            isTargeted: $isDropTargeted
        ) { providers in
            DisplayPilotLog.clipboard.notice(
                "Clipboard library collection drop target received providers=\(providers.count, privacy: .public)"
            )
            let copying = NSEvent.modifierFlags.contains(.option)
            return ClipboardDragPayload.loadFirst(from: providers) { payload in
                if let entryPayload = payload?.entryPayload, !entryPayload.isEmpty {
                    Task { await store.assign(entryPayload, to: collection.id, copying: copying) }
                } else if let collectionPayload = payload?.collectionPayload {
                    Task { await store.reorderCollection(collectionPayload, before: collection.id) }
                }
            }
        }
        .help(L10n.string(
            "clipboard.library.collection.drop.help",
            "Einträge oder Snippets hier ablegen"
        ))
        .contextMenu {
            Button {
                store.select(.collection(collection.id))
            } label: {
                Label(L10n.string("common.open", "Öffnen"), systemImage: "folder")
            }
            Divider()
            Button(action: edit) {
                Label(L10n.string("common.rename", "Umbenennen"), systemImage: "pencil")
            }
            Button(action: edit) {
                Label(
                    L10n.string("clipboard.collection.properties", "Eigenschaften"),
                    systemImage: "slider.horizontal.3"
                )
            }
            Divider()
            Button(L10n.string("common.delete", "Löschen"), role: .destructive, action: delete)
        }
        .onHover { isHovered = $0 }
        .animation(.easeOut(duration: 0.12), value: isDropTargeted)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(collection.name)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { store.select(.collection(collection.id)) }
        .accessibilityHint(L10n.string(
            "clipboard.library.collection.drop.help",
            "Einträge oder Snippets hier ablegen"
        ))
    }

    private var background: Color {
        if isTargeted { return collection.displayColor.opacity(0.20) }
        if store.selection == .collection(collection.id) { return Color.accentColor.opacity(0.16) }
        if isHovered { return Color.primary.opacity(0.07) }
        return .clear
    }

    private var isTargeted: Bool {
        isDropTargeted
    }

}

struct ClipboardCollectionEndDropTarget: View {
    let isHorizontal: Bool
    var externallyTargeted = false
    let reorderToEnd: (ClipboardCollectionDragPayload) -> Void
    @State private var isTargeted = false

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(isVisuallyTargeted ? Color.accentColor.opacity(0.28) : Color.primary.opacity(0.035))
            .overlay {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(Color.accentColor, lineWidth: isVisuallyTargeted ? 2 : 0)
            }
            .frame(
                width: isHorizontal ? 12 : nil,
                height: isHorizontal ? 32 : 10
            )
            .frame(maxWidth: isHorizontal ? nil : .infinity)
            .onDrop(
                of: [ClipboardDragPayload.contentType],
                isTargeted: $isTargeted
            ) { providers in
                DisplayPilotLog.clipboard.notice(
                    "Clipboard collection end drop target received providers=\(providers.count, privacy: .public)"
                )
                return ClipboardDragPayload.loadFirst(from: providers) { payload in
                    guard let collectionPayload = payload?.collectionPayload else { return }
                    reorderToEnd(collectionPayload)
                }
            }
            .help(L10n.string(
                "clipboard.collection.reorder.end",
                "Ordner ans Ende verschieben"
            ))
            .accessibilityLabel(L10n.string(
                "clipboard.collection.reorder.end",
                "Ordner ans Ende verschieben"
            ))
            .accessibilityIdentifier("clipboard.collection.reorder.end")
    }

    private var isVisuallyTargeted: Bool { isTargeted || externallyTargeted }
}
