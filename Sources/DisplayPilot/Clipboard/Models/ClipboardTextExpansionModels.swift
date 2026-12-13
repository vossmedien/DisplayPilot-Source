import Foundation

enum ClipboardTextExpansionRuntimeState: Equatable, Sendable {
    case disabled
    case loading
    case ready
    case missingPermissions
    case failed
}

struct ClipboardTextExpansionKeyword: Equatable, Sendable {
    var snippetID: String
    var keyword: String

    init?(snippet: ClipboardSnippet) {
        guard snippet.isExpansionEnabled,
              let keyword = snippet.keyword?.trimmingCharacters(in: .whitespacesAndNewlines),
              !keyword.isEmpty,
              keyword.count <= 80
        else { return nil }
        self.snippetID = snippet.id
        self.keyword = keyword
    }

    init(snippetID: String, keyword: String) {
        self.snippetID = snippetID
        self.keyword = keyword
    }

    static func unambiguous(_ values: [ClipboardTextExpansionKeyword]) -> [ClipboardTextExpansionKeyword] {
        var valuesByKeyword: [String: ClipboardTextExpansionKeyword] = [:]
        for value in values where !value.keyword.isEmpty && value.keyword.count <= 80 {
            if let existing = valuesByKeyword[value.keyword] {
                valuesByKeyword[value.keyword] = existing.snippetID <= value.snippetID ? existing : value
            } else {
                valuesByKeyword[value.keyword] = value
            }
        }
        let uniqueValues = Array(valuesByKeyword.values)
        return uniqueValues.filter { candidate in
            !uniqueValues.contains { other in
                other.snippetID != candidate.snippetID
                    && (other.keyword.hasPrefix(candidate.keyword) || candidate.keyword.hasPrefix(other.keyword))
            }
        }.sorted {
            if $0.keyword.count == $1.keyword.count { return $0.snippetID < $1.snippetID }
            return $0.keyword.count > $1.keyword.count
        }
    }
}

struct ClipboardTextExpansionDestination: Equatable, Sendable {
    var processIdentifier: Int32
    var bundleIdentifier: String
    var applicationName: String?
}

struct ClipboardTextExpansionTrigger: Equatable, Sendable {
    var keyword: ClipboardTextExpansionKeyword
    var destination: ClipboardTextExpansionDestination
    var token: UInt64
}

enum ClipboardTextExpansionError: LocalizedError, Equatable, Sendable {
    case permissionsRequired
    case eventTapUnavailable
    case outputTooLarge
    case eventCreationFailed

    var errorDescription: String? {
        switch self {
        case .permissionsRequired:
            L10n.string(
                "clipboard.expansion.error.permissions",
                "Bedienungshilfen und Eingabeüberwachung sind für die Texterweiterung erforderlich."
            )
        case .eventTapUnavailable:
            L10n.string(
                "clipboard.expansion.error.eventTap",
                "Die globale Tastaturüberwachung konnte nicht gestartet werden."
            )
        case .outputTooLarge:
            L10n.string("clipboard.expansion.error.outputTooLarge", "Das Snippet ist für die Texterweiterung zu groß.")
        case .eventCreationFailed:
            L10n.string("clipboard.expansion.error.events", "Die Texterweiterung konnte keine Tastenevents erzeugen.")
        }
    }
}

struct ClipboardTextExpansionMatcher: Sendable {
    private(set) var suffix = ""
    private var keywords: [ClipboardTextExpansionKeyword] = []
    private var maximumKeywordLength = 0

    init(keywords: [ClipboardTextExpansionKeyword] = []) {
        configure(keywords: keywords)
    }

    mutating func configure(keywords values: [ClipboardTextExpansionKeyword]) {
        keywords = ClipboardTextExpansionKeyword.unambiguous(values)
        maximumKeywordLength = keywords.map { $0.keyword.count }.max() ?? 0
        reset()
    }

    mutating func ingest(_ characters: String) -> ClipboardTextExpansionKeyword? {
        guard maximumKeywordLength > 0, !characters.isEmpty else { return nil }
        suffix.append(contentsOf: characters)
        if suffix.count > maximumKeywordLength {
            suffix = String(suffix.suffix(maximumKeywordLength))
        }
        return keywords.first { suffix.hasSuffix($0.keyword) }
    }

    mutating func deleteBackward() {
        if !suffix.isEmpty { suffix.removeLast() }
    }

    mutating func reset() {
        suffix.removeAll(keepingCapacity: true)
    }
}

struct ClipboardTextExpansionEventPlan: Equatable, Sendable {
    enum Action: Equatable, Sendable {
        case deleteBackward
        case insert(String)
        case moveLeft
    }

    var actions: [Action]

    static func make(keyword: String, replacement: String, cursorOffsetFromEnd: Int?) -> Self {
        var actions = Array(repeating: Action.deleteBackward, count: keyword.count)
        let chunks = replacement.chunkedByCharacters(maximumCount: 24)
        actions.append(contentsOf: chunks.map(Action.insert))
        actions.append(contentsOf: Array(
            repeating: Action.moveLeft,
            count: min(max(cursorOffsetFromEnd ?? 0, 0), replacement.count)
        ))
        return Self(actions: actions)
    }
}

private extension String {
    func chunkedByCharacters(maximumCount: Int) -> [String] {
        guard !isEmpty else { return [] }
        var chunks: [String] = []
        var start = startIndex
        while start < endIndex {
            let end = index(start, offsetBy: maximumCount, limitedBy: endIndex) ?? endIndex
            chunks.append(String(self[start..<end]))
            start = end
        }
        return chunks
    }
}
