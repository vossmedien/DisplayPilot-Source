import Foundation

extension ClipboardClassification {
    var localizedTitle: String {
        switch self {
        case .text: L10n.string("clipboard.classification.text", "Text")
        case .link: L10n.string("clipboard.classification.link", "Links")
        case .image: L10n.string("clipboard.classification.image", "Bilder")
        case .file: L10n.string("clipboard.classification.file", "Dateien")
        case .color: L10n.string("clipboard.classification.color", "Farben")
        case .code: L10n.string("clipboard.classification.code", "Code")
        case .json: L10n.string("clipboard.classification.json", "JSON")
        case .email: L10n.string("clipboard.classification.email", "E-Mail-Adressen")
        case .phoneNumber: L10n.string("clipboard.classification.phone", "Telefonnummern")
        case .task: L10n.string("clipboard.classification.task", "Aufgaben")
        case .finance: L10n.string("clipboard.classification.finance", "Finanzen")
        case .shopping: L10n.string("clipboard.classification.shopping", "Einkauf")
        case .travel: L10n.string("clipboard.classification.travel", "Reise")
        case .event: L10n.string("clipboard.classification.event", "Termine")
        case .address: L10n.string("clipboard.classification.address", "Adressen")
        case .reference: L10n.string("clipboard.classification.reference", "Referenz")
        }
    }

    var systemImage: String {
        switch self {
        case .text: "text.alignleft"
        case .link: "link"
        case .image: "photo"
        case .file: "doc"
        case .color: "paintpalette"
        case .code: "chevron.left.forwardslash.chevron.right"
        case .json: "curlybraces"
        case .email: "at"
        case .phoneNumber: "phone"
        case .task: "checkmark.circle"
        case .finance: "eurosign.circle"
        case .shopping: "cart"
        case .travel: "airplane"
        case .event: "calendar"
        case .address: "mappin.and.ellipse"
        case .reference: "bookmark"
        }
    }
}

extension ClipboardItemKind {
    var systemImage: String {
        switch self {
        case .text: "text.alignleft"
        case .richText: "textformat"
        case .link: "link"
        case .image: "photo"
        case .color: "paintpalette"
        case .files: "doc.on.doc"
        case .pdf: "doc.richtext"
        case .mixed: "square.stack.3d.up"
        case .unknown: "doc"
        }
    }
}
