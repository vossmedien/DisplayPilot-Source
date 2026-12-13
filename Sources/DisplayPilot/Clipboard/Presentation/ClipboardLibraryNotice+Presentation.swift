import Foundation

extension ClipboardLibraryNotice {
    var localizedTitle: String {
        switch self {
        case .copied:
            L10n.string("clipboard.library.notice.copied", "In die Zwischenablage kopiert")
        case .saved:
            L10n.string("clipboard.library.notice.saved", "Gespeichert")
        case .assigned(let collection):
            L10n.format("clipboard.library.notice.assigned", "Zu „%@“ hinzugefügt", collection)
        case .deleted:
            L10n.string("clipboard.library.notice.deleted", "Gelöscht")
        case .transformed:
            L10n.string("clipboard.library.notice.transformed", "Transformiert und kopiert")
        case .sent(let device):
            L10n.format("clipboard.library.notice.sent", "An %@ gesendet", device)
        case .stackCreated(let count):
            L10n.plural(
                "clipboard.library.notice.stackCreated",
                count: count,
                zero: "Leeren Stack erstellt",
                one: "Stack mit einem Eintrag erstellt",
                other: "Stack mit %d Einträgen erstellt"
            )
        case .stackCleared:
            L10n.string("clipboard.library.notice.stackCleared", "Stack geleert")
        case .movedToProtectedArea:
            L10n.string(
                "clipboard.library.notice.movedToProtectedArea",
                "In den geschützten Bereich verschoben"
            )
        case .movedToProtectedAreaAsPlainText:
            L10n.string(
                "clipboard.library.notice.movedToProtectedAreaAsPlainText",
                "Als reiner Text in den geschützten Bereich verschoben"
            )
        case .exported:
            L10n.string("clipboard.library.notice.exported", "Verschlüsselt exportiert")
        case .imported(let result):
            [
                L10n.plural(
                    "clipboard.library.notice.imported.collections",
                    count: result.collectionCount,
                    zero: "keine Sammlungen",
                    one: "eine Sammlung",
                    other: "%d Sammlungen"
                ),
                L10n.plural(
                    "clipboard.library.notice.imported.rules",
                    count: result.smartCollectionCount,
                    zero: "keine Regel",
                    one: "eine Regel",
                    other: "%d Regeln"
                ),
                L10n.plural(
                    "clipboard.library.notice.imported.snippets",
                    count: result.snippetCount,
                    zero: "keine Snippets",
                    one: "ein Snippet",
                    other: "%d Snippets"
                )
            ].joined(separator: " · ")
        }
    }

    var systemImage: String {
        switch self {
        case .copied: "doc.on.clipboard"
        case .saved, .assigned, .imported, .exported: "checkmark.circle"
        case .deleted: "trash"
        case .transformed: "wand.and.stars"
        case .sent: "paperplane"
        case .stackCreated: "square.stack.3d.up"
        case .stackCleared: "square.stack.3d.up.slash"
        case .movedToProtectedArea, .movedToProtectedAreaAsPlainText: "lock.shield"
        }
    }
}
