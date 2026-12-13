import AppKit
import SwiftUI

struct ClipboardShelfScopeChip: View {
    let option: ClipboardShelfScopeOption
    let isSelected: Bool
    var isExternallyDropTargeted = false
    let stackRemainingCount: Int?
    let select: () -> Void
    let assign: (ClipboardLibraryDragPayload, String, Bool) -> Void
    let reorder: (ClipboardCollectionDragPayload, String?) -> Void
    let editCollection: (ClipboardCollection) -> Void
    let deleteCollection: (ClipboardCollection) -> Void
    let moveToProtectedArea: (ClipboardLibraryDragPayload) -> Void
    let moveToHistory: (ClipboardLibraryDragPayload) -> Void
    @State private var isDropTargeted = false
    @State private var isHovered = false

    @ViewBuilder
    var body: some View {
        if case let .collection(collectionID) = option.scope {
            button
                .modifier(ClipboardCollectionDragSourceModifier(collectionID: collectionID))
                .onDrop(
                    of: [ClipboardDragPayload.contentType],
                    isTargeted: $isDropTargeted
                ) { providers in
                    guard let collectionID = option.collection?.id else { return false }
                    DisplayPilotLog.clipboard.notice(
                        "Clipboard shelf collection drop target received providers=\(providers.count, privacy: .public)"
                    )
                    let copying = NSEvent.modifierFlags.contains(.option)
                    return ClipboardDragPayload.loadFirst(from: providers) { payload in
                        if let entryPayload = payload?.entryPayload, !entryPayload.isEmpty {
                            assign(entryPayload, collectionID, copying)
                        } else if let collectionPayload = payload?.collectionPayload {
                            reorder(collectionPayload, collectionID)
                        }
                    }
                }
                .help(L10n.format(
                    "clipboard.shelf.collection.drop.help",
                    "In Ordner %@ ablegen",
                    option.title
                ))
                .contextMenu {
                    if let collection = option.collection {
                        Button(action: select) {
                            Label(L10n.string("common.open", "Öffnen"), systemImage: "folder")
                        }
                        Divider()
                        Button { editCollection(collection) } label: {
                            Label(L10n.string("common.rename", "Umbenennen"), systemImage: "pencil")
                        }
                        Button { editCollection(collection) } label: {
                            Label(
                                L10n.string("clipboard.collection.properties", "Eigenschaften"),
                                systemImage: "slider.horizontal.3"
                            )
                        }
                        Divider()
                        Button(role: .destructive) { deleteCollection(collection) } label: {
                            Label(L10n.string("common.delete", "Löschen"), systemImage: "trash")
                        }
                    }
                }
        } else if option.scope == .protected || option.scope == .history {
            transferDropTarget(button)
                .help(option.scope == .protected
                      ? L10n.string(
                            "clipboard.shelf.protected.drop.help",
                            "Einträge hier ablegen, um sie zu schützen"
                        )
                      : L10n.string(
                            "clipboard.shelf.history.drop.help",
                            "Geschützte Einträge hier ablegen, um sie in den Verlauf zu verschieben"
                        ))
        } else {
            // "Angeheftet" is not a transfer target: a protected entry must not
            // silently become a normal history entry by dropping it there.
            button
                .help(option.title)
        }
    }

    /// The protected scope accepts ordinary entries and the history scope
    /// accepts protected records, so entries move in and out by dragging.
    @ViewBuilder
    private func transferDropTarget<Content: View>(_ content: Content) -> some View {
        content.onDrop(
            of: [ClipboardDragPayload.contentType],
            isTargeted: $isDropTargeted
        ) { providers in
            ClipboardDragPayload.loadFirst(from: providers) { payload in
                guard let entryPayload = payload?.entryPayload else { return }
                switch ClipboardShelfStore.transferDropDestination(
                    for: option.scope,
                    payload: entryPayload
                ) {
                case .protectedArea:
                    moveToProtectedArea(entryPayload)
                case .history:
                    moveToHistory(entryPayload)
                case .rejected:
                    return
                }
            }
        }
    }

    private var button: some View {
        HStack(spacing: 6) {
            if let collection = option.collection {
                ClipboardCollectionIconView(collection: collection, size: 12.5)
            } else {
                Image(systemName: option.systemImage)
                    .font(.system(size: 12.5, weight: .semibold))
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(option.title)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                if isTargeted, let collection = option.collection {
                    Text(L10n.format(
                        "clipboard.collection.drop.target",
                        "In %@ ablegen",
                        collection.name
                    ))
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(collection.displayColor)
                        .lineLimit(1)
                }
            }
            if let stackRemainingCount {
                Text(stackRemainingCount.formatted())
                    .font(.system(size: 11).monospacedDigit())
                    .padding(.horizontal, 5)
                    .frame(height: 17)
                    .background(.quaternary, in: Capsule())
                    .fixedSize()
            }
        }
        .foregroundStyle(isSelected || isTargeted || isHovered ? Color.primary : Color.secondary)
        .padding(.horizontal, 9)
        .frame(height: isTargeted ? 38 : 32)
        .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        .onTapGesture(perform: select)
        .onHover { isHovered = $0 }
        .background(
            buttonBackground,
            in: RoundedRectangle(cornerRadius: 7, style: .continuous)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .stroke(buttonOutlineColor, lineWidth: buttonOutlineWidth)
        }
        .scaleEffect(isTargeted ? 1.035 : 1)
        .shadow(
            color: (option.collection?.displayColor ?? .clear).opacity(isTargeted ? 0.24 : 0),
            radius: 7,
            y: 2
        )
        .animation(.easeOut(duration: 0.12), value: isTargeted)
        .accessibilityLabel(option.title)
        .accessibilityAddTraits(.isButton)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction { select() }
    }

    private var collectionColor: Color {
        option.collection?.displayColor ?? Color.accentColor
    }

    private var buttonBackground: Color {
        if isTargeted { return collectionColor.opacity(0.24) }
        if isSelected { return Color.accentColor.opacity(isHovered ? 0.28 : 0.20) }
        if isHovered { return Color.primary.opacity(0.07) }
        return .clear
    }

    private var buttonOutlineColor: Color {
        if isTargeted { return collectionColor }
        if isSelected { return Color.accentColor.opacity(0.45) }
        return .clear
    }

    private var buttonOutlineWidth: CGFloat {
        if isTargeted { return 2 }
        if isSelected { return 1 }
        return 0
    }

    private var isTargeted: Bool { isDropTargeted || isExternallyDropTargeted }

}
