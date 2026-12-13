import Foundation

enum ClipboardTransformationOperation: Codable, Equatable, Sendable {
    case plainText
    case trim
    case uppercase
    case lowercase
    case prettyJSON
    case minifiedJSON
    case markdownLink
    case urlEncode
    case cleanURL(excludedDomains: [String])
    case join(separator: String)
    case cleanWhitespace
    case listToCSV
    case listToTSV
    case ocrTableToTSV
    case codeBlock(language: String?)
}

enum ClipboardTransformationError: LocalizedError, Equatable, Sendable {
    case noText
    case invalidJSON
    case missingURL
    case outputTooLarge
    case invalidTable

    var errorDescription: String? {
        switch self {
        case .noText:
            L10n.string("clipboard.transform.error.noText", "Für diese Aktion wurde kein Text gefunden.")
        case .invalidJSON:
            L10n.string("clipboard.transform.error.invalidJSON", "Der ausgewählte Inhalt ist kein gültiges JSON.")
        case .missingURL:
            L10n.string("clipboard.transform.error.missingURL", "Für den Markdown-Link wurde keine URL gefunden.")
        case .outputTooLarge:
            L10n.string("clipboard.transform.error.tooLarge", "Das Transformationsergebnis ist zu groß.")
        case .invalidTable:
            L10n.string("clipboard.transform.error.invalidTable", "Der Inhalt konnte nicht als Tabelle erkannt werden.")
        }
    }
}

struct ClipboardSnippetRenderContext: Equatable, Sendable {
    var now: Date
    var clipboardTexts: [String]
    var applicationName: String?
    var workspaceName: String?
    var answers: [String: String]
    var localeIdentifier: String
    var timeZoneIdentifier: String

    init(
        now: Date = Date(),
        clipboardTexts: [String] = [],
        applicationName: String? = nil,
        workspaceName: String? = nil,
        answers: [String: String] = [:],
        localeIdentifier: String = Locale.current.identifier,
        timeZoneIdentifier: String = TimeZone.current.identifier
    ) {
        self.now = now
        self.clipboardTexts = clipboardTexts
        self.applicationName = applicationName
        self.workspaceName = workspaceName
        self.answers = answers
        self.localeIdentifier = localeIdentifier
        self.timeZoneIdentifier = timeZoneIdentifier
    }
}

struct ClipboardSnippetRenderResult: Equatable, Sendable {
    var text: String
    var cursorOffsetFromEnd: Int?
    var unresolvedPrompts: [String]

    var isReady: Bool { unresolvedPrompts.isEmpty }
}

struct ClipboardSnippetPromptRequest: Identifiable, Equatable, Sendable {
    var id: String
    var snippetID: String
    var snippetName: String
    var promptNames: [String]
    var answers: [String: String]

    init(snippet: ClipboardSnippet, promptNames: [String]) {
        id = UUID().uuidString
        snippetID = snippet.id
        snippetName = snippet.name
        self.promptNames = promptNames
        answers = Dictionary(uniqueKeysWithValues: promptNames.map { ($0, "") })
    }
}
