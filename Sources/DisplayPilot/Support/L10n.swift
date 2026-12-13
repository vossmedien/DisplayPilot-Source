import Foundation

enum L10n {
    static func string(_ key: String, _ fallback: String) -> String {
        localizedString(key, fallback: fallback, language: nil)
    }

    static func format(_ key: String, _ fallback: String, _ arguments: CVarArg...) -> String {
        let localizedFormat = string(key, fallback)
        return String(format: localizedFormat, locale: .current, arguments: arguments)
    }

    static func plural(
        _ key: String,
        count: Int,
        zero: String,
        one: String,
        other: String,
        language: String? = nil
    ) -> String {
        let suffix = count == 0 ? "zero" : count == 1 ? "one" : "other"
        let fallback = count == 0 ? zero : count == 1 ? one : other
        let format = localizedString("\(key).\(suffix)", fallback: fallback, language: language)
        let locale = language.map(Locale.init(identifier:)) ?? .current
        return String(format: format, locale: locale, arguments: [count])
    }

    static func localizedString(
        _ key: String,
        fallback: String,
        language: String?
    ) -> String {
        let bundle = localizedBundle(language: language)
        let value = NSLocalizedString(key, bundle: bundle, value: fallback, comment: "")
        return LocalizationStressMode.current.apply(to: value)
    }

    static var resourceBundle: Bundle {
        Bundle.main.bundleIdentifier == "de.vossmedien.DisplayPilot" ? .main : .module
    }

    private static func localizedBundle(language: String?) -> Bundle {
        guard let language,
              let path = resourceBundle.path(forResource: language, ofType: "lproj"),
              let bundle = Bundle(path: path)
        else {
            return resourceBundle
        }
        return bundle
    }
}

enum LocalizationStressMode: String, CaseIterable, Sendable {
    case disabled
    case pseudo
    case longGerman = "long-de"

    static var current: LocalizationStressMode {
#if DEBUG
        let prefix = "--localization-stress="
        guard let argument = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix(prefix) }) else {
            return .disabled
        }
        return LocalizationStressMode(rawValue: String(argument.dropFirst(prefix.count))) ?? .disabled
#else
        return .disabled
#endif
    }

    func apply(to value: String) -> String {
        switch self {
        case .disabled:
            value
        case .pseudo:
            "⟦\(Self.transformOutsideFormatTokens(value, transform: Self.pseudoTransform)) ···⟧"
        case .longGerman:
            Self.transformOutsideFormatTokens(value) { text in
                text + " — ausführliche Beschreibung für den aktuellen Arbeitsbereich"
            }
        }
    }

    private static func transformOutsideFormatTokens(
        _ value: String,
        transform: (String) -> String
    ) -> String {
        let pattern = #"%(?:\d+\$)?[-+# 0']*(?:\d+|\*)?(?:\.(?:\d+|\*))?[hlLzjtq]*[@dDiuUxXoOfFeEgGaAcCsSp%]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return transform(value) }
        let matches = regex.matches(in: value, range: NSRange(value.startIndex..., in: value))
        var result = ""
        var cursor = value.startIndex
        for match in matches {
            guard let range = Range(match.range, in: value) else { continue }
            result += transform(String(value[cursor..<range.lowerBound]))
            result += value[range]
            cursor = range.upperBound
        }
        result += transform(String(value[cursor...]))
        return result
    }

    private static func pseudoTransform(_ value: String) -> String {
        let replacements: [Character: Character] = [
            "a": "å", "A": "Å", "e": "ë", "E": "Ë", "i": "ï", "I": "Ï",
            "o": "ø", "O": "Ø", "u": "ü", "U": "Ü", "s": "š", "S": "Š"
        ]
        return String(value.map { replacements[$0] ?? $0 })
    }
}
