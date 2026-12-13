import Foundation

extension SQLiteClipboardRepository {
    /// Version of the blind-index content. Bumping it re-tokenizes existing items
    /// on the next prepare, for example when new source metadata becomes
    /// searchable.
    static let clipboardSearchIndexVersion = 1

    /// Adds the copied website URL to the blind index. Older items were indexed
    /// without it, so searching for a domain only found captures made after the
    /// change. The pass rewrites tokens only; payloads and fingerprints stay.
    func migrateSearchIndexIfNeeded(connection: ClipboardSQLiteConnection) async throws {
        guard try storedSearchIndexVersion(connection: connection) != Self.clipboardSearchIndexVersion else {
            return
        }
        var cursor: Int64?
        var unreadableItemCount = 0
        while true {
            let page = try searchIndexPage(afterSequence: cursor, limit: 128, connection: connection)
            guard !page.isEmpty else { break }
            for entry in page {
                try Task.checkCancellation()
                cursor = entry.sequence
                let item: ClipboardItem
                switch try await itemForReindex(id: entry.id) {
                case .readable(let readable): item = readable
                case .missing: continue
                case .unreadable:
                    unreadableItemCount += 1
                    continue
                }
                let tokens = try await blindIndex.itemTokens(for: searchableText(for: item))
                try connection.transaction {
                    try replaceTokens(tokens, itemID: item.id, connection: connection)
                }
            }
        }
        if unreadableItemCount > 0 {
            DisplayPilotLog.clipboard.error(
                "Clipboard search reindex kept the old tokens of \(unreadableItemCount, privacy: .public) unreadable items"
            )
        }
        try markSearchIndexMigrated(connection: connection)
    }

    private enum ReindexCandidate {
        case readable(ClipboardItem)
        case missing
        case unreadable
    }

    /// An item that no longer opens with this Mac's clipboard key keeps its
    /// previous tokens instead of failing `prepare()`; see
    /// `isUnreadableRecordError` for what still aborts the pass.
    private func itemForReindex(id: String) async throws -> ReindexCandidate {
        do {
            guard let item = try await item(id: id) else { return .missing }
            return .readable(item)
        } catch where Self.isUnreadableRecordError(error) {
            return .unreadable
        }
    }

    private func storedSearchIndexVersion(connection: ClipboardSQLiteConnection) throws -> Int? {
        let statement = try connection.statement(
            "SELECT value FROM clipboard_repository_metadata WHERE key = ? LIMIT 1",
            operation: "read clipboard search index version"
        )
        try statement.bind("clipboardSearchIndexVersion", at: 1)
        guard try statement.step(),
              let value = String(data: statement.data(at: 0), encoding: .utf8)
        else { return nil }
        return Int(value)
    }

    private func markSearchIndexMigrated(connection: ClipboardSQLiteConnection) throws {
        let statement = try connection.statement(
            """
            INSERT INTO clipboard_repository_metadata(key, value, updated_at) VALUES(?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at
            """,
            operation: "write clipboard search index version"
        )
        try statement.bind("clipboardSearchIndexVersion", at: 1)
        try statement.bind(String(Self.clipboardSearchIndexVersion), at: 2)
        try statement.bind(Date().timeIntervalSince1970, at: 3)
        _ = try statement.step()
    }

    private func searchIndexPage(
        afterSequence: Int64?,
        limit: Int,
        connection: ClipboardSQLiteConnection
    ) throws -> [ClipboardSearchIndexCandidate] {
        let sql = afterSequence == nil
            ? "SELECT id, sequence FROM clipboard_items ORDER BY sequence ASC, id ASC LIMIT ?"
            : "SELECT id, sequence FROM clipboard_items WHERE sequence > ? ORDER BY sequence ASC, id ASC LIMIT ?"
        let statement = try connection.statement(sql, operation: "page clipboard search index migration")
        if let afterSequence {
            try statement.bind(afterSequence, at: 1)
            try statement.bind(Int64(max(limit, 1)), at: 2)
        } else {
            try statement.bind(Int64(max(limit, 1)), at: 1)
        }
        var values: [ClipboardSearchIndexCandidate] = []
        while try statement.step() {
            guard let identifier = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            values.append(ClipboardSearchIndexCandidate(id: identifier, sequence: statement.int64(at: 1)))
        }
        return values
    }
}

private struct ClipboardSearchIndexCandidate {
    let id: String
    let sequence: Int64
}
