import Foundation

extension SQLiteClipboardRepository {
    static let semanticContentIdentityVersion = 3

    func migrateSemanticContentIdentityIfNeeded(
        connection: ClipboardSQLiteConnection
    ) async throws {
        guard try semanticContentIdentityVersion(connection: connection)
            != Self.semanticContentIdentityVersion else { return }

        var sequenceCursor: Int64?
        while true {
            let page = try semanticMigrationPage(
                afterSequence: sequenceCursor,
                limit: 128,
                connection: connection
            )
            guard !page.isEmpty else { break }
            for candidate in page {
                try Task.checkCancellation()
                sequenceCursor = candidate.sequence
                guard let item = try await self.item(id: candidate.id) else { continue }
                let semanticFingerprint = try await fingerprint(for: item)
                guard let matchingID = try itemID(
                    forFingerprint: semanticFingerprint,
                    connection: connection
                ) else {
                    try rewriteFingerprint(
                        semanticFingerprint,
                        itemID: item.id,
                        connection: connection
                    )
                    continue
                }
                guard matchingID != item.id,
                      let existing = try await self.item(id: matchingID)
                else { continue }

                let pair = [existing, item]
                let survivorID = stableSurvivor(in: pair).id
                let merged = mergeExisting(pair, survivorID: survivorID)
                try await persist(
                    merged,
                    fingerprint: semanticFingerprint,
                    removingDuplicateIDs: Set(pair.map(\.id)).subtracting([survivorID]),
                    connection: connection
                )
            }
        }
        try markSemanticContentIdentityMigrated(connection: connection)
    }

    private func semanticContentIdentityVersion(
        connection: ClipboardSQLiteConnection
    ) throws -> Int? {
        let statement = try connection.statement(
            "SELECT value FROM clipboard_repository_metadata WHERE key = ? LIMIT 1",
            operation: "read semantic content identity version"
        )
        try statement.bind("semanticContentIdentityVersion", at: 1)
        guard try statement.step(),
              let value = String(data: statement.data(at: 0), encoding: .utf8)
        else { return nil }
        return Int(value)
    }

    private func semanticMigrationPage(
        afterSequence: Int64?,
        limit: Int,
        connection: ClipboardSQLiteConnection
    ) throws -> [SemanticMigrationCandidate] {
        let sql: String
        if afterSequence == nil {
            sql = "SELECT id, sequence FROM clipboard_items ORDER BY sequence ASC, id ASC LIMIT ?"
        } else {
            sql = "SELECT id, sequence FROM clipboard_items WHERE sequence > ? ORDER BY sequence ASC, id ASC LIMIT ?"
        }
        let statement = try connection.statement(sql, operation: "page semantic clipboard migration")
        if let afterSequence {
            try statement.bind(afterSequence, at: 1)
            try statement.bind(Int64(max(limit, 1)), at: 2)
        } else {
            try statement.bind(Int64(max(limit, 1)), at: 1)
        }
        var values: [SemanticMigrationCandidate] = []
        while try statement.step() {
            guard let identifier = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            values.append(SemanticMigrationCandidate(id: identifier, sequence: statement.int64(at: 1)))
        }
        return values
    }

    private func rewriteFingerprint(
        _ fingerprint: Data,
        itemID: String,
        connection: ClipboardSQLiteConnection
    ) throws {
        try connection.transaction {
            let statement = try connection.statement(
                "UPDATE clipboard_items SET fingerprint = ?, updated_at = ? WHERE id = ?",
                operation: "rewrite semantic clipboard fingerprint"
            )
            try statement.bind(fingerprint, at: 1)
            try statement.bind(Date().timeIntervalSince1970, at: 2)
            try statement.bind(itemID, at: 3)
            _ = try statement.step()
        }
    }

    private func markSemanticContentIdentityMigrated(
        connection: ClipboardSQLiteConnection
    ) throws {
        let value = Data(String(Self.semanticContentIdentityVersion).utf8)
        try connection.transaction {
            let statement = try connection.statement(
                """
                INSERT INTO clipboard_repository_metadata(key, value, updated_at) VALUES(?, ?, ?)
                ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at
                """,
                operation: "mark semantic clipboard migration"
            )
            try statement.bind("semanticContentIdentityVersion", at: 1)
            try statement.bind(value, at: 2)
            try statement.bind(Date().timeIntervalSince1970, at: 3)
            _ = try statement.step()
        }
    }
}

private struct SemanticMigrationCandidate {
    var id: String
    var sequence: Int64
}
