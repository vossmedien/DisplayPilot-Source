import Foundation

struct ClipboardLibraryArchive: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var exportedAt: Date
    var collections: [ClipboardCollection]
    var smartCollections: [SmartCollectionRule]
    var snippets: [ClipboardSnippet]

    init(
        version: Int = currentVersion,
        exportedAt: Date = Date(),
        collections: [ClipboardCollection],
        smartCollections: [SmartCollectionRule],
        snippets: [ClipboardSnippet]
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.collections = collections
        self.smartCollections = smartCollections
        self.snippets = snippets
    }
}

struct ClipboardLibraryImportResult: Equatable, Sendable {
    var collectionCount: Int
    var smartCollectionCount: Int
    var snippetCount: Int
}

struct ClipboardSourceApplication: Hashable, Identifiable, Sendable {
    var bundleIdentifier: String
    var name: String

    var id: String { bundleIdentifier }
}

struct ClipboardSourceContext: Hashable, Identifiable, Sendable {
    var id: String
    var name: String
}

enum ClipboardLibrarySelection: Hashable, Sendable {
    case history
    case pinned
    case classification(ClipboardClassification)
    case sourceApplication(String)
    case display(String)
    case workspace(String)
    case project(String)
    case collection(String)
    case smartCollection(String)
    case stack
    case snippets
}

enum ClipboardLibraryError: LocalizedError, Equatable, Sendable {
    case emptyName
    case duplicateName
    case invalidArchive
    case unsupportedArchive(Int)
    case itemUnavailable
    case collectionUnavailable
    case oversizedSnippet
    case expansionKeywordRequired
    case invalidExpansionKeyword
    case duplicateExpansionKeyword
    case expansionRequiresInteraction
    case expansionTooLarge

    var errorDescription: String? {
        switch self {
        case .emptyName:
            L10n.string("clipboard.library.error.emptyName", "Bitte gib einen Namen ein.")
        case .duplicateName:
            L10n.string("clipboard.library.error.duplicateName", "Dieser Name wird bereits verwendet.")
        case .invalidArchive:
            L10n.string("clipboard.library.error.invalidArchive", "Die Bibliotheksdatei ist ungültig oder gehört zu einem anderen Schlüssel.")
        case .unsupportedArchive(let version):
            L10n.format("clipboard.library.error.unsupportedArchive", "Bibliotheksversion %d wird nicht unterstützt.", version)
        case .itemUnavailable:
            L10n.string("clipboard.library.error.itemUnavailable", "Der Zwischenablageeintrag ist nicht mehr verfügbar.")
        case .collectionUnavailable:
            L10n.string("clipboard.library.error.collectionUnavailable", "Die Sammlung ist nicht mehr verfügbar.")
        case .oversizedSnippet:
            L10n.string("clipboard.library.error.oversizedSnippet", "Das Snippet überschreitet die maximale Größe.")
        case .expansionKeywordRequired:
            L10n.string("clipboard.library.error.expansionKeywordRequired", "Für die Texterweiterung ist ein Kürzel erforderlich.")
        case .invalidExpansionKeyword:
            L10n.string("clipboard.library.error.invalidExpansionKeyword", "Das Kürzel muss 2 bis 80 Zeichen lang sein und darf keine Leerzeichen enthalten.")
        case .duplicateExpansionKeyword:
            L10n.string("clipboard.library.error.duplicateExpansionKeyword", "Dieses Kürzel wird bereits von einem anderen aktiven Snippet verwendet.")
        case .expansionRequiresInteraction:
            L10n.string("clipboard.library.error.expansionRequiresInteraction", "Automatische Texterweiterungen können keine {{ask:…}}-Abfragen enthalten.")
        case .expansionTooLarge:
            L10n.string("clipboard.library.error.expansionTooLarge", "Automatische Texterweiterungen sind auf 64 KB begrenzt.")
        }
    }
}
