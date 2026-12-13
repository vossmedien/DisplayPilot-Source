import SwiftUI

extension ClipboardShelfCard {
    var cardMetadata: some View {
        HStack(spacing: 6) {
            if cell.item.hasCustomName { copiedAtLabel }
            ClipboardSourceURLButton(sourceURL: cell.item.sourceWebURL, compact: true) {
                store.openSourceWebsite(itemID: cell.id)
            }
            Spacer(minLength: 0)
            if showsPinAction {
                ClipboardShelfPinButton(
                    isPinned: cell.item.isPinned,
                    isDisabled: store.isPerformingAction,
                    accessibilityIdentifier: "clipboard.shelf.pin.\(cell.id)",
                    action: { store.togglePinned(itemID: cell.id) }
                )
            }
            shortcutCue
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .frame(width: cardWidth, height: 32)
    }

    var sourceApplicationLabel: String {
        cell.item.sourceApplicationName
            ?? L10n.string("clipboard.source.unknown", "Unbekannte App")
    }

    var copiedAtLabel: some View {
        Text(cell.item.copiedAt.formatted(.relative(presentation: .numeric, unitsStyle: .abbreviated)))
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .fixedSize()
            .help(cell.item.copiedAt.formatted(date: .abbreviated, time: .shortened))
    }

    @ViewBuilder
    private var shortcutCue: some View {
        if let sequenceSelectionNumber {
            Text("#\(sequenceSelectionNumber)")
                .font(.system(size: 11.5).monospacedDigit())
                .foregroundStyle(Color.accentColor)
                .frame(minWidth: 24)
        } else if let quickPasteNumber {
            Text("⌘\(quickPasteNumber)")
                .font(.system(size: 11.5).monospacedDigit())
                .frame(minWidth: 24)
        }
    }
}
