import Foundation

extension SQLiteClipboardRepository {
    func deleteItemsSerialized(ids: Set<String>) async throws -> ClipboardRepositoryCleanupResult {
        try Task.checkCancellation()
        guard !ids.isEmpty else {
            return ClipboardRepositoryCleanupResult(removedItemCount: 0, removedBlobCount: 0, reclaimedBytes: 0)
        }
        let connection = try preparedConnection()
        let selected = try cleanupCandidates(connection: connection).filter { ids.contains($0.id) }
        var references: [ClipboardBlobReference] = []
        for candidate in selected {
            references += try blobReferences(itemID: candidate.id, connection: connection)
        }
        try Task.checkCancellation()
        try connection.transaction {
            let statement = try connection.statement("DELETE FROM clipboard_items WHERE id = ?", operation: "delete item")
            for candidate in selected {
                try statement.bind(candidate.id, at: 1)
                _ = try statement.step()
                try statement.reset()
                try recordHistorySyncChange(id: candidate.id, operation: "delete", connection: connection)
            }
        }
        for reference in references { try await blobStore.delete(reference) }
        return ClipboardRepositoryCleanupResult(
            removedItemCount: selected.count,
            removedBlobCount: references.count,
            reclaimedBytes: selected.reduce(0) { $0 + $1.storageBytes }
        )
    }

    func deleteHistorySerialized(copiedAfter date: Date) async throws -> ClipboardRepositoryCleanupResult {
        let connection = try preparedConnection()
        let selected = try cleanupCandidates(connection: connection).filter { $0.lastCopiedAt >= date }
        var references: [ClipboardBlobReference] = []
        for candidate in selected {
            references += try blobReferences(itemID: candidate.id, connection: connection)
        }
        try connection.transaction {
            let statement = try connection.statement(
                "DELETE FROM clipboard_items WHERE id = ?",
                operation: "delete recent clipboard history"
            )
            for candidate in selected {
                try statement.bind(candidate.id, at: 1)
                _ = try statement.step()
                try statement.reset()
                try recordHistorySyncChange(id: candidate.id, operation: "delete", connection: connection)
            }
        }
        for reference in references { try await blobStore.delete(reference) }
        return ClipboardRepositoryCleanupResult(
            removedItemCount: selected.count,
            removedBlobCount: references.count,
            reclaimedBytes: selected.reduce(0) { $0 + $1.storageBytes }
        )
    }

    func deleteAllSerialized() async throws {
        let connection = try preparedConnection()
        // Includes entries that retention already dropped here but that other devices still hold.
        let identifiers = try Set(allHistoryItemIDs(connection: connection))
            .union(syncedHistoryEntityIDs(connection: connection))
            .sorted()
        try connection.transaction {
            try connection.execute("DELETE FROM clipboard_items", operation: "delete clipboard history")
            try connection.execute("DELETE FROM clipboard_stacks", operation: "delete clipboard stacks")
            try connection.execute(
                "DELETE FROM clipboard_sync_scope_changes WHERE entity_type = 'historyItem'",
                operation: "replace clipboard history sync changes"
            )
            for identifier in identifiers {
                try recordHistorySyncChange(id: identifier, operation: "delete", connection: connection)
            }
        }
        try await blobStore.removeAll()
        try connection.execute("PRAGMA wal_checkpoint(TRUNCATE)", operation: "checkpoint clipboard deletion")
    }

    func resetStorageAndEncryptionSerialized() async throws {
        isPrepared = false
        searchReader = nil
        connection = nil
        if fileManager.fileExists(atPath: locations.rootDirectory.path) {
            try fileManager.removeItem(at: locations.rootDirectory)
        }
        try await crypto.eraseLocalKey()
        try await prepareSerialized()
    }

    func cleanupSerialized(
        expiredBefore: Date?,
        maximumStorageBytes: Int64
    ) async throws -> ClipboardRepositoryCleanupResult {
        let connection = try preparedConnection()
        let candidates = try cleanupCandidates(connection: connection)
        var remainingBytes = candidates.reduce(Int64(0)) { $0 + $1.storageBytes }
        let boundedMaximum = max(maximumStorageBytes, 0)
        var selected: [CleanupCandidate] = []
        for candidate in candidates where !candidate.isProtected {
            let isExpired = expiredBefore.map { candidate.lastCopiedAt < $0 } ?? false
            guard isExpired || remainingBytes > boundedMaximum else { continue }
            selected.append(candidate)
            remainingBytes -= candidate.storageBytes
        }

        var references: [ClipboardBlobReference] = []
        for candidate in selected {
            references += try blobReferences(itemID: candidate.id, connection: connection)
        }
        // Retention and quota are a property of this Mac: the eviction is never synced
        // as a deletion. A queued upload is dropped, or it would be read as one.
        try connection.transaction {
            let statement = try connection.statement("DELETE FROM clipboard_items WHERE id = ?", operation: "cleanup item")
            let dropUpload = try connection.statement(
                """
                DELETE FROM clipboard_sync_scope_changes
                WHERE entity_type = 'historyItem' AND operation = 'upsert' AND entity_id = ?
                """,
                operation: "drop evicted history upload"
            )
            for candidate in selected {
                try statement.bind(candidate.id, at: 1)
                _ = try statement.step()
                try statement.reset()
                try dropUpload.bind(candidate.id, at: 1)
                _ = try dropUpload.step()
                try dropUpload.reset()
            }
        }
        for reference in references { try await blobStore.delete(reference) }
        return ClipboardRepositoryCleanupResult(
            removedItemCount: selected.count,
            removedBlobCount: references.count,
            reclaimedBytes: selected.reduce(0) { $0 + $1.storageBytes }
        )
    }

    private func cleanupCandidates(connection: ClipboardSQLiteConnection) throws -> [CleanupCandidate] {
        let statement = try connection.statement(
            """
            SELECT i.id, i.is_pinned, i.last_copied_at, i.storage_bytes,
                   EXISTS(SELECT 1 FROM clipboard_collection_items c WHERE c.item_id = i.id)
            FROM clipboard_items i
            ORDER BY i.last_copied_at ASC
            """,
            operation: "read cleanup candidates"
        )
        var candidates: [CleanupCandidate] = []
        while try statement.step() {
            guard let id = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            candidates.append(CleanupCandidate(
                id: id,
                isPinned: statement.int64(at: 1) != 0,
                lastCopiedAt: Date(timeIntervalSince1970: statement.double(at: 2)),
                storageBytes: statement.int64(at: 3),
                belongsToCollection: statement.int64(at: 4) != 0
            ))
        }
        return candidates
    }

    private func syncedHistoryEntityIDs(connection: ClipboardSQLiteConnection) throws -> [String] {
        let statement = try connection.statement(
            """
            SELECT DISTINCT entity_id FROM clipboard_sync_scope_ledger
            WHERE entity_type = 'historyItem' AND is_deleted = 0
            """,
            operation: "read synced clipboard history identifiers"
        )
        var identifiers: [String] = []
        while try statement.step() {
            guard let identifier = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            identifiers.append(identifier)
        }
        return identifiers
    }

    private func allHistoryItemIDs(connection: ClipboardSQLiteConnection) throws -> [String] {
        let statement = try connection.statement(
            "SELECT id FROM clipboard_items ORDER BY sequence ASC",
            operation: "read clipboard history identifiers"
        )
        var identifiers: [String] = []
        while try statement.step() {
            guard let identifier = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            identifiers.append(identifier)
        }
        return identifiers
    }
}

private struct CleanupCandidate {
    var id: String
    var isPinned: Bool
    var lastCopiedAt: Date
    var storageBytes: Int64
    var belongsToCollection: Bool

    var isProtected: Bool { isPinned || belongsToCollection }
}
