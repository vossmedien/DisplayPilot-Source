import Foundation

extension String {
    var foldedForPalette: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func fuzzyWordContains(_ needle: String) -> Bool {
        split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains { word in
            String(word).fuzzyContainsSubsequence(needle)
        }
    }

    private func fuzzyContainsSubsequence(_ needle: String) -> Bool {
        guard !needle.isEmpty else { return true }
        var index = needle.startIndex
        for character in self where index < needle.endIndex {
            if character == needle[index] { index = needle.index(after: index) }
        }
        return index == needle.endIndex
    }
}
