import Foundation

extension SQLiteClipboardRepository {
    func write(
        item: ClipboardItem,
        fingerprint: Data,
        encryptedPayload: Data,
        storageBytes: Int64,
        tokens: Set<Data>,
        storedItem: StoredClipboardItem,
        removingDuplicateIDs: Set<String>,
        stackRewrites: [ClipboardStackRewrite],
        membershipTimestamps: [String: TimeInterval],
        connection: ClipboardSQLiteConnection
    ) throws {
        try connection.transaction {
            if let name = item.customName {
                try advanceSyncLogicalClock(toAtLeast: name.version.logicalClock, connection: connection)
            }
            try removeDuplicateRows(
                removingDuplicateIDs,
                survivorID: item.id,
                connection: connection
            )
            try upsertRow(
                item: item,
                fingerprint: fingerprint,
                encryptedPayload: encryptedPayload,
                storageBytes: storageBytes,
                connection: connection
            )
            try replaceTokens(tokens, itemID: item.id, connection: connection)
            try replaceBlobReferences(storedItem, connection: connection)
            try replaceCollectionMemberships(
                item.collectionIDs,
                itemID: item.id,
                addedAtByCollectionID: membershipTimestamps,
                connection: connection
            )
            try applyStackRewrites(stackRewrites, connection: connection)
            try recordHistorySyncChange(id: item.id, operation: "upsert", connection: connection)
        }
    }

    private func applyStackRewrites(
        _ rewrites: [ClipboardStackRewrite],
        connection: ClipboardSQLiteConnection
    ) throws {
        for rewrite in rewrites {
            let statement: ClipboardSQLiteStatement
            if let payload = rewrite.encryptedPayload {
                statement = try connection.statement(
                    "UPDATE clipboard_stacks SET encrypted_payload = ?, updated_at = ? WHERE id = ?",
                    operation: "rebind semantic duplicate in clipboard stack"
                )
                try statement.bind(payload, at: 1)
                try statement.bind(Date().timeIntervalSince1970, at: 2)
                try statement.bind(rewrite.id, at: 3)
            } else {
                statement = try connection.statement(
                    "DELETE FROM clipboard_stacks WHERE id = ?",
                    operation: "delete empty rebound clipboard stack"
                )
                try statement.bind(rewrite.id, at: 1)
            }
            _ = try statement.step()
        }
    }

    private func removeDuplicateRows(
        _ identifiers: Set<String>,
        survivorID: String,
        connection: ClipboardSQLiteConnection
    ) throws {
        guard !identifiers.isEmpty else { return }
        let rebindScopedLedger = try connection.statement(
            "UPDATE clipboard_sync_scope_ledger SET local_entity_id = ? WHERE local_entity_id = ?",
            operation: "rebind scoped duplicate history mappings"
        )
        let rebindLegacyLedger = try connection.statement(
            "UPDATE clipboard_sync_ledger SET local_entity_id = ? WHERE local_entity_id = ?",
            operation: "rebind legacy duplicate history mappings"
        )
        let delete = try connection.statement(
            "DELETE FROM clipboard_items WHERE id = ?",
            operation: "delete semantic clipboard duplicate"
        )
        for identifier in identifiers.sorted() {
            for statement in [rebindScopedLedger, rebindLegacyLedger] {
                try statement.bind(survivorID, at: 1)
                try statement.bind(identifier, at: 2)
                _ = try statement.step()
                try statement.reset()
            }
            try delete.bind(identifier, at: 1)
            _ = try delete.step()
            try delete.reset()
            try recordHistorySyncChange(id: identifier, operation: "delete", connection: connection)
        }
    }

    func upsertRow(
        item: ClipboardItem,
        fingerprint: Data,
        encryptedPayload: Data,
        storageBytes: Int64,
        connection: ClipboardSQLiteConnection
    ) throws {
        let statement = try connection.statement(Self.upsertSQL, operation: "write clipboard item")
        try statement.bind(item.id, at: 1)
        try statement.bind(item.sequence, at: 2)
        try statement.bind(item.occurredAt.timeIntervalSince1970, at: 3)
        try statement.bind(item.observedAt.timeIntervalSince1970, at: 4)
        try statement.bind(item.firstCopiedAt.timeIntervalSince1970, at: 5)
        try statement.bind(item.lastCopiedAt.timeIntervalSince1970, at: 6)
        try statement.bind(item.kind.rawValue, at: 7)
        try statement.bind(Int64(item.isPinned ? 1 : 0), at: 8)
        try statement.bind(Int64(item.copyCount), at: 9)
        try statement.bind(fingerprint, at: 10)
        try statement.bind(encryptedPayload, at: 11)
        try statement.bind(storageBytes, at: 12)
        try statement.bind(Date().timeIntervalSince1970, at: 13)
        _ = try statement.step()
    }

    func replaceTokens(_ tokens: Set<Data>, itemID: String, connection: ClipboardSQLiteConnection) throws {
        let delete = try connection.statement(
            "DELETE FROM clipboard_search_tokens WHERE item_id = ?",
            operation: "delete item search tokens"
        )
        try delete.bind(itemID, at: 1)
        _ = try delete.step()

        let insert = try connection.statement(
            "INSERT INTO clipboard_search_tokens(item_id, token) VALUES(?, ?)",
            operation: "insert item search token"
        )
        for token in tokens {
            try insert.bind(itemID, at: 1)
            try insert.bind(token, at: 2)
            _ = try insert.step()
            try insert.reset()
        }
    }

    func replaceBlobReferences(_ item: StoredClipboardItem, connection: ClipboardSQLiteConnection) throws {
        let delete = try connection.statement(
            "DELETE FROM clipboard_item_blobs WHERE item_id = ?",
            operation: "delete item blob references"
        )
        try delete.bind(item.id, at: 1)
        _ = try delete.step()

        let insert = try connection.statement(Self.insertBlobSQL, operation: "insert item blob reference")
        for representation in item.representations {
            guard case .blob(let reference) = representation.storage else { continue }
            try insert.bind(item.id, at: 1)
            try insert.bind(representation.id, at: 2)
            try insert.bind(reference.identifier, at: 3)
            try insert.bind(reference.encryptedByteCount, at: 4)
            _ = try insert.step()
            try insert.reset()
        }
    }

    func blobReferences(itemID: String, connection: ClipboardSQLiteConnection) throws -> [ClipboardBlobReference] {
        let statement = try connection.statement(
            "SELECT blob_identifier, encrypted_bytes FROM clipboard_item_blobs WHERE item_id = ?",
            operation: "read item blob references"
        )
        try statement.bind(itemID, at: 1)
        var references: [ClipboardBlobReference] = []
        while try statement.step() {
            guard let identifier = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            references.append(ClipboardBlobReference(identifier: identifier, encryptedByteCount: statement.int64(at: 1)))
        }
        return references
    }

    private static let upsertSQL = """
    INSERT INTO clipboard_items(
        id, sequence, occurred_at, observed_at, first_copied_at, last_copied_at, kind,
        is_pinned, copy_count, fingerprint, encrypted_payload, storage_bytes, updated_at
    ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(id) DO UPDATE SET
        sequence=excluded.sequence, occurred_at=excluded.occurred_at, observed_at=excluded.observed_at,
        first_copied_at=excluded.first_copied_at, last_copied_at=excluded.last_copied_at,
        kind=excluded.kind, is_pinned=excluded.is_pinned, copy_count=excluded.copy_count,
        fingerprint=excluded.fingerprint, encrypted_payload=excluded.encrypted_payload,
        storage_bytes=excluded.storage_bytes, updated_at=excluded.updated_at
    """

    private static let insertBlobSQL = """
    INSERT INTO clipboard_item_blobs(item_id, representation_id, blob_identifier, encrypted_bytes)
    VALUES(?, ?, ?, ?)
    """
}
