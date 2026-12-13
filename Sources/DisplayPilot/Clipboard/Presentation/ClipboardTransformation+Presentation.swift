import Foundation

enum ClipboardTransformationChoice: String, CaseIterable, Identifiable, Sendable {
    case plainText
    case trim
    case uppercase
    case lowercase
    case prettyJSON
    case minifiedJSON
    case markdownLink
    case urlEncode
    case cleanURL
    case joinLines
    case joinComma
    case joinTab

    var id: String { rawValue }

    var operation: ClipboardTransformationOperation {
        switch self {
        case .plainText: .plainText
        case .trim: .trim
        case .uppercase: .uppercase
        case .lowercase: .lowercase
        case .prettyJSON: .prettyJSON
        case .minifiedJSON: .minifiedJSON
        case .markdownLink: .markdownLink
        case .urlEncode: .urlEncode
        case .cleanURL: .cleanURL(excludedDomains: [])
        case .joinLines: .join(separator: "\n")
        case .joinComma: .join(separator: ", ")
        case .joinTab: .join(separator: "\t")
        }
    }

    var localizedTitle: String {
        switch self {
        case .plainText: L10n.string("clipboard.transform.plainText", "Reiner Text")
        case .trim: L10n.string("clipboard.transform.trim", "Leerraum entfernen")
        case .uppercase: L10n.string("clipboard.transform.uppercase", "GROSSBUCHSTABEN")
        case .lowercase: L10n.string("clipboard.transform.lowercase", "kleinbuchstaben")
        case .prettyJSON: L10n.string("clipboard.transform.prettyJSON", "JSON formatieren")
        case .minifiedJSON: L10n.string("clipboard.transform.minifiedJSON", "JSON minifizieren")
        case .markdownLink: L10n.string("clipboard.transform.markdownLink", "Markdown-Link")
        case .urlEncode: L10n.string("clipboard.transform.urlEncode", "URL-kodieren")
        case .cleanURL: L10n.string("clipboard.cleanURL.action", "Clean URL")
        case .joinLines: L10n.string("clipboard.transform.joinLines", "Mit Zeilenumbruch verbinden")
        case .joinComma: L10n.string("clipboard.transform.joinComma", "Mit Komma verbinden")
        case .joinTab: L10n.string("clipboard.transform.joinTab", "Mit Tab verbinden")
        }
    }

    var systemImage: String {
        switch self {
        case .plainText: "textformat"
        case .trim: "text.trim"
        case .uppercase, .lowercase: "textformat.size"
        case .prettyJSON, .minifiedJSON: "curlybraces"
        case .markdownLink: "link"
        case .urlEncode: "percent"
        case .cleanURL: "link.badge.plus"
        case .joinLines, .joinComma, .joinTab: "link.badge.plus"
        }
    }
}

extension ClipboardTransformationOperation {
    var requiresCleanURLFeature: Bool {
        if case .cleanURL = self { return true }
        return false
    }
}
