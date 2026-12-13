import Foundation

enum ClipboardCustomScriptLanguage: String, Codable, CaseIterable, Identifiable, Sendable {
    case javaScript
    case shell

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .javaScript:
            "JavaScript"
        case .shell:
            L10n.string("clipboard.script.language.shell", "Shell")
        }
    }

    var systemImage: String {
        switch self {
        case .javaScript: "curlybraces.square"
        case .shell: "terminal"
        }
    }
}

struct ClipboardCustomScript: Codable, Equatable, Identifiable, Sendable {
    static let maximumNameLength = 80
    static let maximumSourceBytes = 64 * 1_024
    static let maximumCount = 40

    var id: String
    var name: String
    var language: ClipboardCustomScriptLanguage
    var source: String
    var timeoutSeconds: Double
    var isEnabled: Bool

    init(
        id: String = UUID().uuidString,
        name: String,
        language: ClipboardCustomScriptLanguage,
        source: String,
        timeoutSeconds: Double = 5,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.name = name
        self.language = language
        self.source = source
        self.timeoutSeconds = timeoutSeconds
        self.isEnabled = isEnabled
    }

    func normalized() -> ClipboardCustomScript? {
        let normalizedName = String(
            name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Self.maximumNameLength)
        )
        let normalizedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedName.isEmpty,
              !normalizedSource.isEmpty,
              normalizedSource.utf8.count <= Self.maximumSourceBytes
        else { return nil }
        var value = self
        value.id = id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? UUID().uuidString
            : id
        value.name = normalizedName
        value.source = normalizedSource
        value.timeoutSeconds = min(max(timeoutSeconds, 1), 30)
        return value
    }

    static func template(for language: ClipboardCustomScriptLanguage) -> ClipboardCustomScript {
        switch language {
        case .javaScript:
            ClipboardCustomScript(
                name: L10n.string("clipboard.script.template.javascript", "Text großschreiben"),
                language: .javaScript,
                source: "return input.toUpperCase();"
            )
        case .shell:
            ClipboardCustomScript(
                name: L10n.string("clipboard.script.template.shell", "Zeilen sortieren"),
                language: .shell,
                source: "LC_ALL=C sort"
            )
        }
    }
}
