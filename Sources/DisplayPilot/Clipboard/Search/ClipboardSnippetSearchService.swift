import Foundation

actor ClipboardSnippetSearchService {
    func matching(
        _ snippets: [ClipboardSnippet],
        query: String,
        collectionID: String?,
        limit: Int
    ) -> [ClipboardSnippet] {
        let normalizedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return snippets.lazy
            .filter { snippet in
                guard let collectionID else { return true }
                return snippet.collectionIDs.contains(collectionID)
            }
            .filter { snippet in
                normalizedQuery.isEmpty
                    || snippet.name.localizedCaseInsensitiveContains(normalizedQuery)
                    || snippet.template.localizedCaseInsensitiveContains(normalizedQuery)
                    || snippet.keyword?.localizedCaseInsensitiveContains(normalizedQuery) == true
            }
            .prefix(max(limit, 0))
            .map { $0 }
    }
}
