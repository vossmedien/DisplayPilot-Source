import Foundation

struct ClipboardBlindIndexService: ClipboardBlindIndexing {
    private let crypto: any ClipboardCryptographic
    private let locale = Locale(identifier: "en_US_POSIX")

    init(crypto: any ClipboardCryptographic) {
        self.crypto = crypto
    }

    func itemTokens(for text: String) async throws -> Set<Data> {
        let normalized = normalize(text)
        var values: Set<NamespacedValue> = []
        for word in words(in: normalized) {
            values.insert(NamespacedValue(namespace: "word", value: word))
            for prefix in prefixes(of: word) {
                values.insert(NamespacedValue(namespace: "prefix", value: prefix))
            }
        }
        for trigram in trigrams(of: normalized) {
            values.insert(NamespacedValue(namespace: "trigram", value: trigram))
        }
        return try await hashed(values)
    }

    func queryTokens(for text: String) async throws -> Set<Data> {
        let normalized = normalize(text)
        guard !normalized.isEmpty else { return [] }
        let values: Set<NamespacedValue>
        if normalized.count < 3 {
            values = [NamespacedValue(namespace: "prefix", value: normalized)]
        } else {
            values = Set(trigrams(of: normalized).map { NamespacedValue(namespace: "trigram", value: $0) })
        }
        return try await hashed(values)
    }

    func verifies(query: String, candidate: String) -> Bool {
        let needle = normalize(query)
        return needle.isEmpty || normalize(candidate).contains(needle)
    }

    private func hashed(_ values: Set<NamespacedValue>) async throws -> Set<Data> {
        var result: Set<Data> = []
        result.reserveCapacity(values.count)
        for value in values {
            result.insert(try await crypto.blindToken(for: Data(value.value.utf8), namespace: value.namespace))
        }
        return result
    }

    private func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: locale)
            .precomposedStringWithCanonicalMapping
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    private func words(in text: String) -> [String] {
        text.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "_" }).map(String.init)
    }

    private func prefixes(of word: String) -> [String] {
        let maximum = min(word.count, 12)
        guard maximum >= 1 else { return [] }
        return (1...maximum).map { String(word.prefix($0)) }
    }

    private func trigrams(of text: String) -> [String] {
        let characters = Array(text)
        guard characters.count >= 3 else { return [] }
        return (0...(characters.count - 3)).map { String(characters[$0...($0 + 2)]) }
    }
}

private struct NamespacedValue: Hashable {
    var namespace: String
    var value: String
}
