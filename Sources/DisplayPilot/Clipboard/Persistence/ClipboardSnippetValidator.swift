import Foundation

enum ClipboardSnippetValidator {
    static func validate(_ snippet: ClipboardSnippet, existing: [ClipboardSnippet]) throws {
        guard snippet.template.utf8.count <= 1_048_576 else {
            throw ClipboardLibraryError.oversizedSnippet
        }
        guard snippet.isExpansionEnabled else { return }
        guard let keyword = snippet.keyword else {
            throw ClipboardLibraryError.expansionKeywordRequired
        }
        guard (2...80).contains(keyword.count),
              keyword.rangeOfCharacter(from: .whitespacesAndNewlines.union(.controlCharacters)) == nil
        else { throw ClipboardLibraryError.invalidExpansionKeyword }
        guard snippet.template.utf8.count <= 64 * 1_024 else {
            throw ClipboardLibraryError.expansionTooLarge
        }
        guard !snippet.template.contains("{{ask:") else {
            throw ClipboardLibraryError.expansionRequiresInteraction
        }
        guard !existing.contains(where: { existingSnippet in
            guard existingSnippet.id != snippet.id,
                  existingSnippet.isExpansionEnabled,
                  let existingKeyword = existingSnippet.keyword
            else { return false }
            return existingKeyword == keyword
                || existingKeyword.hasPrefix(keyword)
                || keyword.hasPrefix(existingKeyword)
        }) else { throw ClipboardLibraryError.duplicateExpansionKeyword }
    }
}
