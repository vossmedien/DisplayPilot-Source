import Foundation

struct RuleBasedClipboardClassifier: ClipboardClassifying, Sendable {
    func classifications(for candidate: ClipboardCaptureCandidate) async -> Set<ClipboardClassification> {
        var values: Set<ClipboardClassification> = []
        let kinds = Set(candidate.representations.map(\.kind))
        if !kinds.isDisjoint(with: [.plainText, .richText, .html, .custom]) { values.insert(.text) }
        if kinds.contains(.url) { values.insert(.link) }
        if kinds.contains(.image) { values.insert(.image) }
        if kinds.contains(.fileURLs) { values.insert(.file) }
        if kinds.contains(.color) { values.insert(.color) }

        let text = candidate.representations.compactMap(\.stringValue).joined(separator: "\n")
        values.formUnion(classifications(forText: text))
        return values
    }

    func classifications(forText text: String) -> Set<ClipboardClassification> {
        var values: Set<ClipboardClassification> = text.isEmpty ? [] : [.text]
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if looksLikeURL(trimmed) { values.insert(.link) }
        if looksLikeJSON(trimmed) { values.insert(.json) }
        if looksLikeCode(trimmed) { values.insert(.code) }
        if matches(#"^[^\s@]+@[^\s@]+\.[^\s@]+$"#, in: trimmed) { values.insert(.email) }
        if matches(#"^\+?[0-9][0-9 ()/.-]{5,}[0-9]$"#, in: trimmed) { values.insert(.phoneNumber) }
        return values
    }

    private func looksLikeURL(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace), let url = URL(string: text), let scheme = url.scheme else {
            return false
        }
        return ["http", "https", "ftp", "mailto", "tel"].contains(scheme.lowercased())
    }

    private func looksLikeJSON(_ text: String) -> Bool {
        guard let first = text.first, first == "{" || first == "[", let data = text.data(using: .utf8) else {
            return false
        }
        return (try? JSONSerialization.jsonObject(with: data)) != nil
    }

    private func looksLikeCode(_ text: String) -> Bool {
        guard text.count >= 12 else { return false }
        let markers = ["func ", "class ", "struct ", "import ", "const ", "let ", "var ", "<?php", "#!/"]
        return markers.contains(where: text.contains) ||
            (text.contains("\n") && text.contains("{") && text.contains("}"))
    }

    private func matches(_ pattern: String, in value: String) -> Bool {
        value.range(of: pattern, options: .regularExpression) != nil
    }
}
