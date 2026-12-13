import Foundation

extension ClipboardItemKind {
    var localizedTitle: String {
        switch self {
        case .text: L10n.string("clipboard.kind.text", "Text")
        case .richText: L10n.string("clipboard.kind.richText", "Formatierter Text")
        case .link: L10n.string("clipboard.kind.link", "Link")
        case .image: L10n.string("clipboard.kind.image", "Bild")
        case .color: L10n.string("clipboard.kind.color", "Farbe")
        case .files: L10n.string("clipboard.kind.files", "Dateien")
        case .pdf: L10n.string("clipboard.kind.pdf", "PDF")
        case .mixed: L10n.string("clipboard.kind.mixed", "Mehrere Inhalte")
        case .unknown: L10n.string("clipboard.kind.unknown", "Inhalt")
        }
    }
}
