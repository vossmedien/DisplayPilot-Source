import Foundation

enum ClipboardShelfAccessibilityText {
    static func label(for item: ClipboardShelfPresentationItem) -> String {
        var components = [item.title]
        let preview = item.previewText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !preview.isEmpty, preview != item.title {
            components.append(String(preview.prefix(180)))
        }
        components.append(L10n.format(
            "clipboard.shelf.card.type",
            "Typ: %@",
            item.isSnippet ? L10n.string("clipboard.shelf.snippet.kind", "Snippet") : item.kind.localizedTitle
        ))
        if let source = item.sourceApplicationName {
            components.append(L10n.format("clipboard.shelf.card.source", "Quelle: %@", source))
            if !item.sourceConfidence.isVerifiedForPresentation {
                components.append(item.sourceConfidence.localizedPresentationDetail)
            }
        }
        if let sourceURL = ClipboardSourceURL.sanitized(item.sourceWebURL) {
            components.append(L10n.format("clipboard.source.webURL", "Website-Quelle: %@", sourceURL))
        }
        if !item.isFromCurrentDevice, let device = item.sourceDeviceName {
            components.append(L10n.format("clipboard.shelf.card.device", "Gerät: %@", device))
        }
        if !item.collectionNames.isEmpty {
            components.append(L10n.format(
                "clipboard.shelf.card.folders",
                "Ordner: %@",
                item.collectionNames.joined(separator: ", ")
            ))
        }
        if item.isPinned {
            components.append(L10n.string("clipboard.shelf.card.pinned", "Angeheftet"))
        }
        if item.copyCount > 1 {
            components.append(L10n.plural(
                "clipboard.shelf.card.copies",
                count: item.copyCount,
                zero: "Noch nicht kopiert",
                one: "Einmal kopiert",
                other: "%d-mal kopiert"
            ))
        }
        return components.joined(separator: ". ")
    }

    static func hint(quickPasteNumber: Int?) -> String {
        var components = [L10n.string("clipboard.shelf.card.pasteHint", "Mit Return einsetzen")]
        if let quickPasteNumber {
            components.append(L10n.format(
                "clipboard.shelf.quickPaste.hint",
                "Mit Befehl-%d direkt einsetzen",
                quickPasteNumber
            ))
        }
        return components.joined(separator: ". ")
    }
}
