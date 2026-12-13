import Foundation

enum LocalTranscriptVocabularyCorrector {
    static func correct(_ transcript: String, vocabulary: [String]) -> String {
        normalizedTerms(vocabulary).reduce(transcript) { corrected, term in
            let canonicalized = replacing(term, with: term, in: corrected)
            guard let alias = spokenAlias(for: term),
                  alias.localizedCaseInsensitiveCompare(term) != .orderedSame
            else { return canonicalized }
            return replacing(alias, with: term, in: canonicalized)
        }
    }

    private static func normalizedTerms(_ vocabulary: [String]) -> [String] {
        var seen: Set<String> = []
        return vocabulary
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.localizedLowercase).inserted }
            .sorted { $0.count > $1.count }
    }

    private static func spokenAlias(for term: String) -> String? {
        var alias = term.replacingOccurrences(
            of: #"([a-z0-9])([A-Z])"#,
            with: "$1 $2",
            options: .regularExpression
        )
        alias = alias.replacingOccurrences(of: "_", with: " ")
        alias = alias.replacingOccurrences(of: "-", with: " ")
        alias = alias.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return alias == term ? nil : alias
    }

    private static func replacing(
        _ candidate: String,
        with replacement: String,
        in transcript: String
    ) -> String {
        guard candidate.count >= 2 else { return transcript }
        let escaped = NSRegularExpression.escapedPattern(for: candidate)
        let leadingBoundary = boundaryNeeded(candidate.first) ? #"(?<![\p{L}\p{N}_])"# : ""
        let trailingBoundary = boundaryNeeded(candidate.last) ? #"(?![\p{L}\p{N}_])"# : ""
        guard let expression = try? NSRegularExpression(
            pattern: leadingBoundary + escaped + trailingBoundary,
            options: [.caseInsensitive]
        ) else { return transcript }
        let mutable = NSMutableString(string: transcript)
        let range = NSRange(location: 0, length: mutable.length)
        for match in expression.matches(in: transcript, range: range).reversed() {
            mutable.replaceCharacters(in: match.range, with: replacement)
        }
        return mutable as String
    }

    private static func boundaryNeeded(_ character: Character?) -> Bool {
        character?.isLetter == true || character?.isNumber == true || character == "_"
    }
}
