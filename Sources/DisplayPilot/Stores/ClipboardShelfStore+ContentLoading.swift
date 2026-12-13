import Foundation

struct ClipboardShelfLoadedContent: Sendable {
    var items: [ClipboardItem] = []
    var snippets: [ClipboardSnippet] = []
}

@MainActor
extension ClipboardShelfStore {
    func content(
        for scope: ClipboardShelfScope,
        query: String,
        limit: Int,
        repository: any ClipboardRepositoryAccess
    ) async throws -> ClipboardShelfLoadedContent {
        var searchQuery = ClipboardSearchQuery(text: query, limit: limit)
        switch scope {
        case .history:
            let items: [ClipboardItem]
            if query.isEmpty {
                items = try await repository.recent(limit: limit, beforeSequence: nil)
            } else {
                items = try await repository.search(searchQuery)
            }
            return ClipboardShelfLoadedContent(items: items)
        case .pinned:
            searchQuery.pinnedOnly = true
            return ClipboardShelfLoadedContent(items: try await repository.search(searchQuery))
        case .protected:
            return ClipboardShelfLoadedContent()
        case .snippets:
            return ClipboardShelfLoadedContent(
                snippets: try await matchingSnippets(
                    query: query,
                    collectionID: nil,
                    limit: limit,
                    repository: repository
                )
            )
        case .collection(let id):
            return try await collectionContent(
                id: id,
                query: query,
                searchQuery: searchQuery,
                limit: limit,
                repository: repository
            )
        case .smartCollection(let id):
            guard let rule = smartCollections.first(where: { $0.id == id }) else {
                return ClipboardShelfLoadedContent()
            }
            return ClipboardShelfLoadedContent(
                items: try await repository.items(matching: rule, query: searchQuery)
            )
        case .stack:
            guard let activeStack else { return ClipboardShelfLoadedContent() }
            return ClipboardShelfLoadedContent(
                items: try await stackItems(activeStack, query: query, repository: repository)
            )
        }
    }

    private func collectionContent(
        id: String,
        query: String,
        searchQuery: ClipboardSearchQuery,
        limit: Int,
        repository: any ClipboardRepositoryAccess
    ) async throws -> ClipboardShelfLoadedContent {
        async let itemsRequest = repository.items(
            inCollection: id,
            matching: searchQuery,
            beforeSequence: nil
        )
        async let snippetsRequest = matchingSnippets(
            query: query,
            collectionID: id,
            limit: limit,
            repository: repository
        )
        let content = try await (snippetsRequest, itemsRequest)
        let keptSnippets = Array(content.0.prefix(limit))
        let remainingItemCount = max(limit - keptSnippets.count, 0)
        return ClipboardShelfLoadedContent(
            items: Array(content.1.prefix(remainingItemCount)),
            snippets: keptSnippets
        )
    }

    private func matchingSnippets(
        query: String,
        collectionID: String?,
        limit: Int,
        repository: any ClipboardRepositoryAccess
    ) async throws -> [ClipboardSnippet] {
        let snippets = try await repository.snippets()
        return await snippetSearchService.matching(
            snippets,
            query: query,
            collectionID: collectionID,
            limit: limit
        )
    }

    private func stackItems(
        _ stack: ClipboardStack,
        query: String,
        repository: any ClipboardRepositoryAccess
    ) async throws -> [ClipboardItem] {
        var itemsByID: [String: ClipboardItem] = [:]
        for id in stack.remainingItemIDs {
            if let item = try await repository.item(id: id) { itemsByID[id] = item }
        }
        var normalized = stack
        let availableIDs = Set(itemsByID.keys)
        if availableIDs.count != stack.remainingCount {
            normalized.removeMissingItems(availableIDs)
            if normalized.isActive {
                try await repository.saveStack(normalized)
                activeStack = normalized
            } else {
                try await repository.deleteStack(id: stack.id)
                activeStack = nil
                if scope == .stack { scope = .history }
            }
        }
        let orderedIDs = normalized.remainingItemIDs
        guard !query.isEmpty else { return orderedIDs.compactMap { itemsByID[$0] } }
        let matches = try await repository.search(ClipboardSearchQuery(text: query, limit: 100))
        let matchingIDs = Set(matches.map(\.id))
        return orderedIDs.compactMap { matchingIDs.contains($0) ? itemsByID[$0] : nil }
    }
}
