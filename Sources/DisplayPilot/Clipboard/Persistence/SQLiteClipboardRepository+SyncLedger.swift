import Foundation

extension SQLiteClipboardRepository {
    func syncLedgerEntry(
        scope: ClipboardSyncScope,
        recordName: String
    ) throws -> ClipboardSyncLedgerEntry? {
        let connection = try preparedConnection()
        let statement = try connection.statement(
            """
            SELECT scope_id, record_name, entity_type, entity_id, local_entity_id, modified_at,
                   logical_clock, origin_device_id, is_deleted, transport_revision,
                   transport_metadata, content_digest, updated_at
            FROM clipboard_sync_scope_ledger
            WHERE scope_id = ? AND record_name = ? LIMIT 1
            """,
            operation: "read scoped clipboard sync ledger entry"
        )
        try statement.bind(scope.storageIdentifier, at: 1)
        try statement.bind(recordName, at: 2)
        return try statement.step() ? try syncLedgerEntry(from: statement) : nil
    }

    func purgeSyncTombstonesSerialized(scope: ClipboardSyncScope, olderThan date: Date) throws -> Int {
        let connection = try preparedConnection()
        let count = try connection.statement(
            "SELECT COUNT(*) FROM clipboard_sync_scope_ledger WHERE scope_id = ? AND is_deleted = 1 AND updated_at < ?",
            operation: "count scoped sync tombstones"
        )
        try count.bind(scope.storageIdentifier, at: 1)
        try count.bind(date.timeIntervalSince1970, at: 2)
        guard try count.step() else { throw ClipboardDatabaseError.corrupt }
        let result = Int(count.int64(at: 0))
        let statement = try connection.statement(
            "DELETE FROM clipboard_sync_scope_ledger WHERE scope_id = ? AND is_deleted = 1 AND updated_at < ?",
            operation: "purge scoped sync tombstones"
        )
        try statement.bind(scope.storageIdentifier, at: 1)
        try statement.bind(date.timeIntervalSince1970, at: 2)
        _ = try statement.step()
        return result
    }

    func recordSyncChange(
        id: String,
        kind: ClipboardSyncEntityKind,
        operation: String,
        connection: ClipboardSQLiteConnection,
        excludingScope: ClipboardSyncScope? = nil
    ) throws {
        let logicalClock = try nextSyncLogicalClock(connection: connection)
        let scopes = try registeredSyncScopeIdentifiers(
            requiresHistory: kind == .historyItem,
            connection: connection
        )
            .filter { $0 != excludingScope?.storageIdentifier }
        for scopeID in scopes {
            try insertSyncChange(
                scopeID: scopeID,
                id: id,
                kind: kind,
                operation: operation,
                logicalClock: logicalClock,
                connection: connection
            )
        }
    }

    func syncLedgerEntry(from statement: ClipboardSQLiteStatement) throws -> ClipboardSyncLedgerEntry {
        guard let scopeID = statement.text(at: 0),
              let scope = ClipboardSyncScope(storageIdentifier: scopeID),
              let recordName = statement.text(at: 1),
              let type = statement.text(at: 2),
              let kind = ClipboardSyncEntityKind(rawValue: type),
              let entityID = statement.text(at: 3),
              let origin = statement.text(at: 7)
        else { throw ClipboardDatabaseError.corrupt }
        return ClipboardSyncLedgerEntry(
            scope: scope,
            recordName: recordName,
            entityKind: kind,
            entityIdentifier: entityID,
            localEntityIdentifier: statement.text(at: 4),
            syncVersion: ClipboardSyncVersion(
                modifiedAt: Date(timeIntervalSince1970: statement.double(at: 5)),
                logicalClock: statement.int64(at: 6),
                originDeviceIdentifier: origin
            ),
            isDeleted: statement.int64(at: 8) != 0,
            transportRevision: statement.text(at: 9),
            transportMetadata: statement.optionalData(at: 10),
            contentDigest: statement.optionalData(at: 11),
            updatedAt: Date(timeIntervalSince1970: statement.double(at: 12))
        )
    }

    func upsertSyncLedgerEntry(
        _ entry: ClipboardSyncLedgerEntry,
        connection: ClipboardSQLiteConnection
    ) throws {
        let statement = try connection.statement(Self.scopeLedgerUpsertSQL, operation: "write scoped sync ledger")
        try statement.bind(entry.scope.storageIdentifier, at: 1)
        try statement.bind(entry.recordName, at: 2)
        try statement.bind(entry.entityKind.rawValue, at: 3)
        try statement.bind(entry.entityIdentifier, at: 4)
        try statement.bind(entry.localEntityIdentifier, at: 5)
        try statement.bind(entry.syncVersion.modifiedAt.timeIntervalSince1970, at: 6)
        try statement.bind(entry.syncVersion.logicalClock, at: 7)
        try statement.bind(entry.syncVersion.originDeviceIdentifier, at: 8)
        try statement.bind(entry.isDeleted ? Int64(1) : Int64(0), at: 9)
        try statement.bind(entry.transportRevision, at: 10)
        if let metadata = entry.transportMetadata { try statement.bind(metadata, at: 11) }
        else { try statement.bind(nil as String?, at: 11) }
        if let digest = entry.contentDigest { try statement.bind(digest, at: 12) }
        else { try statement.bind(nil as String?, at: 12) }
        try statement.bind(entry.updatedAt.timeIntervalSince1970, at: 13)
        _ = try statement.step()
    }

    func deleteSyncQueueRows(
        _ identifiers: [Int64],
        scope: ClipboardSyncScope,
        connection: ClipboardSQLiteConnection
    ) throws {
        guard !identifiers.isEmpty else { return }
        let statement = try connection.statement(
            "DELETE FROM clipboard_sync_scope_changes WHERE scope_id = ? AND id = ?",
            operation: "acknowledge scoped clipboard sync changes"
        )
        for identifier in identifiers {
            try statement.bind(scope.storageIdentifier, at: 1)
            try statement.bind(identifier, at: 2)
            _ = try statement.step()
            try statement.reset()
        }
    }

    func deletePendingSyncChanges(
        scope: ClipboardSyncScope,
        kind: ClipboardSyncEntityKind,
        identifier: String,
        connection: ClipboardSQLiteConnection
    ) throws {
        let statement = try connection.statement(
            "DELETE FROM clipboard_sync_scope_changes WHERE scope_id = ? AND entity_type = ? AND entity_id = ?",
            operation: "supersede scoped pending sync changes"
        )
        try statement.bind(scope.storageIdentifier, at: 1)
        try statement.bind(kind.rawValue, at: 2)
        try statement.bind(identifier, at: 3)
        _ = try statement.step()
    }

    private func registeredSyncScopeIdentifiers(
        requiresHistory: Bool,
        connection: ClipboardSQLiteConnection
    ) throws -> [String] {
        let statement = try connection.statement(
            "SELECT scope_id FROM clipboard_sync_scopes WHERE ? = 0 OR includes_history = 1 ORDER BY scope_id",
            operation: "read registered sync scopes"
        )
        try statement.bind(requiresHistory ? Int64(1) : Int64(0), at: 1)
        var result: [String] = []
        while try statement.step() {
            guard let value = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            guard let scope = ClipboardSyncScope(storageIdentifier: value), !scope.isProtectedVault else {
                continue
            }
            result.append(value)
        }
        return result
    }
}

private extension ClipboardSQLiteStatement {
    func optionalData(at index: Int32) -> Data? {
        let value = data(at: index)
        return value.isEmpty ? nil : value
    }
}

private extension SQLiteClipboardRepository {
    static let scopeLedgerUpsertSQL = """
    INSERT INTO clipboard_sync_scope_ledger(
        scope_id, record_name, entity_type, entity_id, local_entity_id, modified_at,
        logical_clock, origin_device_id, is_deleted, transport_revision,
        transport_metadata, content_digest, updated_at
    ) VALUES(?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
    ON CONFLICT(scope_id, record_name) DO UPDATE SET
        entity_type=excluded.entity_type, entity_id=excluded.entity_id,
        local_entity_id=excluded.local_entity_id, modified_at=excluded.modified_at,
        logical_clock=excluded.logical_clock, origin_device_id=excluded.origin_device_id,
        is_deleted=excluded.is_deleted, transport_revision=excluded.transport_revision,
        transport_metadata=excluded.transport_metadata, content_digest=excluded.content_digest,
        updated_at=excluded.updated_at
    """
}
