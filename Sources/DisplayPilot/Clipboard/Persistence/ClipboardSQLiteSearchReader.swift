import Foundation

actor ClipboardSQLiteSearchReader {
    private let connection: ClipboardSQLiteConnection

    init(databaseURL: URL) throws {
        connection = try ClipboardSQLiteConnection(url: databaseURL, mode: .readOnly)
        try connection.execute("PRAGMA query_only=ON", operation: "enable query-only reader")
        try connection.execute("PRAGMA trusted_schema=OFF", operation: "disable reader trusted schema")
    }

    func candidateRows(tokens: Set<Data>, limit: Int) throws -> [StoredClipboardRow] {
        let candidateLimit = min(max(limit * 10, 500), 5_000)
        let statement: ClipboardSQLiteStatement
        if tokens.isEmpty {
            statement = try connection.statement(
                "\(SQLiteClipboardRepository.rowSelect) ORDER BY sequence DESC LIMIT ?",
                operation: "read search candidates"
            )
            try statement.bind(Int64(candidateLimit), at: 1)
        } else {
            statement = try blindIndexStatement(tokens: tokens, limit: candidateLimit)
        }
        var rows: [StoredClipboardRow] = []
        while try statement.step() { rows.append(try StoredClipboardRow(statement: statement)) }
        return rows
    }

    func collectionCandidateRows(
        collectionID: String,
        tokens: Set<Data>,
        beforeSequence: Int64?,
        limit: Int
    ) throws -> [StoredClipboardRow] {
        let candidateLimit = min(max(limit * 10, 500), 5_000)
        let statement = try collectionStatement(
            collectionID: collectionID,
            tokens: tokens,
            beforeSequence: beforeSequence,
            limit: candidateLimit
        )
        var rows: [StoredClipboardRow] = []
        while try statement.step() { rows.append(try StoredClipboardRow(statement: statement)) }
        return rows
    }

    private func blindIndexStatement(tokens: Set<Data>, limit: Int) throws -> ClipboardSQLiteStatement {
        let placeholders = Array(repeating: "?", count: tokens.count).joined(separator: ",")
        let sql = """
        SELECT i.id, i.sequence, i.occurred_at, i.observed_at, i.first_copied_at, i.last_copied_at,
               i.kind, i.is_pinned, i.copy_count, i.fingerprint, i.encrypted_payload, i.storage_bytes
        FROM clipboard_items i
        JOIN clipboard_search_tokens t ON t.item_id = i.id
        WHERE t.token IN (\(placeholders))
        GROUP BY i.id
        HAVING COUNT(DISTINCT t.token) = ?
        ORDER BY i.sequence DESC LIMIT ?
        """
        let statement = try connection.statement(sql, operation: "read blind-index candidates")
        for (offset, token) in tokens.enumerated() { try statement.bind(token, at: Int32(offset + 1)) }
        try statement.bind(Int64(tokens.count), at: Int32(tokens.count + 1))
        try statement.bind(Int64(limit), at: Int32(tokens.count + 2))
        return statement
    }

    private func collectionStatement(
        collectionID: String,
        tokens: Set<Data>,
        beforeSequence: Int64?,
        limit: Int
    ) throws -> ClipboardSQLiteStatement {
        let tokenJoin = tokens.isEmpty ? "" : "JOIN clipboard_search_tokens t ON t.item_id = i.id"
        let tokenClause = tokens.isEmpty
            ? ""
            : "AND t.token IN (\(Array(repeating: "?", count: tokens.count).joined(separator: ",")))"
        let sequenceClause = beforeSequence == nil ? "" : "AND i.sequence < ?"
        let grouping = tokens.isEmpty ? "" : "GROUP BY i.id HAVING COUNT(DISTINCT t.token) = ?"
        let sql = """
        SELECT i.id, i.sequence, i.occurred_at, i.observed_at, i.first_copied_at, i.last_copied_at,
               i.kind, i.is_pinned, i.copy_count, i.fingerprint, i.encrypted_payload, i.storage_bytes
        FROM clipboard_items i
        JOIN clipboard_collection_items c ON c.item_id = i.id
        \(tokenJoin)
        WHERE c.collection_id = ? \(tokenClause) \(sequenceClause)
        \(grouping)
        ORDER BY i.sequence DESC LIMIT ?
        """
        let statement = try connection.statement(sql, operation: "read collection candidates")
        var index: Int32 = 1
        try statement.bind(collectionID, at: index)
        index += 1
        for token in tokens {
            try statement.bind(token, at: index)
            index += 1
        }
        if let beforeSequence {
            try statement.bind(beforeSequence, at: index)
            index += 1
        }
        if !tokens.isEmpty {
            try statement.bind(Int64(tokens.count), at: index)
            index += 1
        }
        try statement.bind(Int64(limit), at: index)
        return statement
    }
}
