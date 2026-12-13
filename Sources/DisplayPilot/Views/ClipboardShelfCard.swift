import AppKit
import SwiftUI

struct ClipboardShelfCard: View {
    @ObservedObject var cell: ClipboardShelfCellModel
    @ObservedObject var store: ClipboardShelfStore
    let style: ClipboardOverlayStyle
    let showsSourceApplication: Bool
    let isSelected: Bool
    let quickPasteNumber: Int?
    let viewportWidth: CGFloat
    let cardWidth: CGFloat
    let dragPayload: ClipboardLibraryDragPayload?
    let isDragSessionActive: Bool
    let isNativeScrollActive: Bool
    let onHover: () -> Void
    let onEdgeHoverChange: (ClipboardShelfEdgeScrollDirection?) -> Void
    let onDragSessionChange: (Bool) -> Void
    @State private var isHovered = false

    private let edgeScrollPolicy = ClipboardShelfEdgeScrollPolicy()

    var body: some View {
        card
            .onContinuousHover(coordinateSpace: .named(ClipboardShelfCoordinateSpace.viewport)) { phase in
            switch phase {
            case .active(let location):
                if isDragSessionActive {
                    isHovered = true
                    onEdgeHoverChange(
                        edgeScrollPolicy.direction(pointerX: location.x, viewportWidth: viewportWidth)
                    )
                    return
                }
                guard !isNativeScrollActive else {
                    if isHovered { isHovered = false }
                    return
                }
                // Select on entering a card, without a delayed task or repeated
                // store updates for every pointer sample. Native scrolling and
                // dragging keep their separate selection contracts above.
                if !isHovered {
                    isHovered = true
                    onHover()
                }
            case .ended:
                if isHovered { isHovered = false }
            }
            }
    }

    private var cardSurface: some View {
        VStack(alignment: .leading, spacing: 0) {
            cardHeader(accentColor: cardAccentColor)
            cardPreview
            cardMetadata
        }
        .frame(width: cardWidth, height: cardHeight)
        .background(cardBackground)
        .clipShape(cardShape)
        .overlay {
            cardShape
                .strokeBorder(borderColor, lineWidth: borderWidth)
        }
        .contentShape(cardShape)
    }

    private var accessibleCard: some View {
        cardSurface
        .onTapGesture {
            if store.isSelectingForDeletion || NSEvent.modifierFlags.contains(.command) {
                store.toggleDeletionSelection(itemID: cell.id)
            } else {
                store.commit(itemID: cell.id)
            }
        }
        .modifier(ClipboardShelfEntryDragSourceModifier(
            payload: dragPayload,
            onDragSessionChange: onDragSessionChange
        ))
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("clipboard.shelf.card.\(cell.id)")
        .accessibilityLabel(ClipboardShelfAccessibilityText.label(for: cell.item))
        .accessibilityHint(store.isSelectingForDeletion
                          ? L10n.string("common.select", "Auswählen")
                          : ClipboardShelfAccessibilityText.hint(quickPasteNumber: quickPasteNumber))
        .accessibilityValue(sequenceAccessibilityValue)
        .accessibilityAction {
            if store.isSelectingForDeletion {
                store.toggleDeletionSelection(itemID: cell.id)
            } else {
                store.commit(itemID: cell.id)
            }
        }
        .help(ClipboardShelfAccessibilityText.label(for: cell.item))
    }

    private var card: some View {
        accessibleCard
        .contextMenu { contextMenu }
        .accessibilityAction(named: L10n.string("common.select", "Auswählen")) {
            store.toggleDeletionSelection(itemID: cell.id)
        }
        .accessibilityAction(named: L10n.string("clipboard.shelf.preview.open", "Vorschau öffnen")) {
            store.openPreview(itemID: cell.id)
        }
        .accessibilityAction(named: L10n.string("clipboard.library.item.copy", "Kopieren")) {
            store.commit(itemID: cell.id, copyOnly: true)
        }
        .accessibilityAction(named: L10n.string("clipboard.shelf.action.paste", "Einfügen")) {
            store.commit(itemID: cell.id)
        }
        .accessibilityAction(named: L10n.string("clipboard.library.item.copyPlain", "Als reinen Text kopieren")) {
            store.commit(itemID: cell.id, asPlainText: true, copyOnly: true)
        }
        .modifier(ClipboardShelfConditionalAccessibilityAction(
            isEnabled: showsPinAction,
            title: pinAccessibilityTitle,
            action: { store.togglePinned(itemID: cell.id) }
        ))
        .modifier(ClipboardShelfConditionalAccessibilityAction(
            isEnabled: ClipboardSourceURL.url(cell.item.sourceWebURL) != nil,
            title: L10n.string("clipboard.source.openWebsite", "Quellwebsite öffnen"),
            action: { store.openSourceWebsite(itemID: cell.id) }
        ))
        .accessibilityAction(named: L10n.string("common.delete", "Löschen")) {
            store.delete(itemID: cell.id)
        }
        .modifier(ClipboardShelfConditionalAccessibilityAction(
            isEnabled: showsPinAction,
            title: sequenceAccessibilityActionTitle,
            action: { store.toggleSequenceSelection(itemID: cell.id) }
        ))
    }

    var showsPinAction: Bool {
        !cell.item.isSnippet && !cell.item.isProtected
    }

    private var pinAccessibilityTitle: String {
        cell.item.isPinned
            ? L10n.string("clipboard.library.item.unpin", "Nicht mehr anheften")
            : L10n.string("clipboard.library.item.pin", "Anheften")
    }

    private var cardHeight: CGFloat { ClipboardShelfMetrics.cardHeight(for: style) }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: ClipboardShelfMetrics.cardCornerRadius,
            style: .continuous
        )
    }

    private var borderColor: Color {
        isSelected || sequenceSelectionNumber != nil
            ? Color.accentColor
            : .primary.opacity(isHovered ? 0.16 : 0.07)
    }

    private var borderWidth: CGFloat {
        isSelected || sequenceSelectionNumber != nil
            ? ClipboardShelfMetrics.cardFocusRingWidth
            : ClipboardShelfMetrics.cardHoverRingWidth
    }

    var sequenceSelectionNumber: Int? {
        store.sequenceSelectionNumber(for: cell.id)
    }

    private var sequenceAccessibilityValue: String {
        guard let number = sequenceSelectionNumber else { return "" }
        if store.isSelectingForDeletion {
            return L10n.format("clipboard.library.selection.count", "%d ausgewählt", 1)
        }
        return L10n.format(
            "clipboard.shelf.sequence.position",
            "Position %d in der Einfügereihenfolge",
            number
        )
    }

    var sequenceAccessibilityActionTitle: String {
        sequenceSelectionNumber == nil
            ? L10n.string("clipboard.shelf.sequence.add", "Zur Einfügereihenfolge hinzufügen")
            : L10n.string("clipboard.shelf.sequence.remove", "Aus Einfügereihenfolge entfernen")
    }

    private var cardAccentColor: Color? {
        if let payload = cell.item.colorPayload {
            return Color(
                .sRGB,
                red: payload.red,
                green: payload.green,
                blue: payload.blue,
                opacity: 1
            )
        }
        if cell.item.isPinned { return .yellow }
        if cell.item.isSnippet { return .purple }
        return switch cell.item.kind {
        case .richText: .indigo
        case .link: .blue
        case .image: .cyan
        case .files: .orange
        case .pdf: .red
        case .mixed: .purple
        case .text, .color, .unknown: nil
        }
    }

    private var cardBackground: some View {
        Color(nsColor: .textBackgroundColor)
            .overlay(Color.primary.opacity(isHovered ? 0.025 : 0))
    }

}
