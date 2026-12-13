import Foundation

extension SQLiteClipboardRepository {
    func row(from statement: ClipboardSQLiteStatement) throws -> StoredClipboardRow {
        try StoredClipboardRow(statement: statement)
    }

    func decodeRows(from statement: ClipboardSQLiteStatement) async throws -> [ClipboardItem] {
        var rows: [StoredClipboardRow] = []
        while try statement.step() { rows.append(try row(from: statement)) }
        var items: [ClipboardItem] = []
        items.reserveCapacity(rows.count)
        for row in rows {
            guard let item = try await decodeIfReadable(row: row) else { continue }
            items.append(item)
        }
        return items
    }

    func search(_ query: ClipboardSearchQuery) async throws -> [ClipboardItem] {
        let reader = try preparedSearchReader()
        let tokens = try await blindIndex.queryTokens(for: query.text)
        let rows = try await reader.candidateRows(tokens: tokens, limit: query.limit)
        var results: [ClipboardItem] = []
        for row in rows {
            guard let item = try await decodeIfReadable(row: row),
                  matches(item, query: query)
            else { continue }
            results.append(item)
            if results.count == query.limit { break }
        }
        return results
    }

    func matches(_ item: ClipboardItem, query: ClipboardSearchQuery) -> Bool {
        if !query.kinds.isEmpty, !query.kinds.contains(item.kind) { return false }
        if !query.classifications.isEmpty, query.classifications.isDisjoint(with: item.classifications) { return false }
        if !query.sourceBundleIdentifiers.isEmpty {
            guard let bundleID = item.source.bundleIdentifier, query.sourceBundleIdentifiers.contains(bundleID) else { return false }
        }
        if !query.deviceIdentifiers.isEmpty, !query.deviceIdentifiers.contains(item.source.deviceIdentifier) { return false }
        if !query.displayIdentifiers.isEmpty {
            guard let displayID = item.source.displayIdentifier,
                  query.displayIdentifiers.contains(displayID)
            else { return false }
        }
        if !query.workspaceIdentifiers.isEmpty {
            guard let workspaceID = item.source.workspaceIdentifier,
                  query.workspaceIdentifiers.contains(workspaceID)
            else { return false }
        }
        if !query.projectIdentifiers.isEmpty {
            guard let projectID = item.source.projectIdentifier,
                  query.projectIdentifiers.contains(projectID)
            else { return false }
        }
        if let range = query.dateRange, !range.contains(item.lastCopiedAt) { return false }
        if query.pinnedOnly, !item.isPinned { return false }
        return blindIndex.verifies(query: query.text, candidate: searchableText(for: item))
    }
}
