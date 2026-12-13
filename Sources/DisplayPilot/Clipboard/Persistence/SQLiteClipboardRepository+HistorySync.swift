import Foundation

extension SQLiteClipboardRepository {
    func recordHistorySyncChange(
        id: String,
        operation: String,
        connection: ClipboardSQLiteConnection
    ) throws {
        guard tracksHistorySync, !appliesRemoteHistory else { return }
        try recordSyncChange(id: id, kind: .historyItem, operation: operation, connection: connection)
    }

    func shouldDeleteMappedHistoryItem(
        scope: ClipboardSyncScope,
        localIdentifier: String,
        excludingRecordName: String,
        connection: ClipboardSQLiteConnection
    ) throws -> Bool {
        let statement = try connection.statement(
            """
            SELECT
                (SELECT COUNT(*) FROM clipboard_sync_scope_ledger
                 WHERE scope_id = ? AND entity_type = ? AND local_entity_id = ?
                   AND record_name != ? AND is_deleted = 0)
                +
                (SELECT COUNT(*) FROM clipboard_sync_scope_changes
                 WHERE scope_id = ? AND entity_type = ? AND entity_id = ?)
            """,
            operation: "read scoped clipboard history sync references"
        )
        try statement.bind(scope.storageIdentifier, at: 1)
        try statement.bind(ClipboardSyncEntityKind.historyItem.rawValue, at: 2)
        try statement.bind(localIdentifier, at: 3)
        try statement.bind(excludingRecordName, at: 4)
        try statement.bind(scope.storageIdentifier, at: 5)
        try statement.bind(ClipboardSyncEntityKind.historyItem.rawValue, at: 6)
        try statement.bind(localIdentifier, at: 7)
        guard try statement.step() else { throw ClipboardDatabaseError.corrupt }
        return statement.int64(at: 0) == 0
    }
}
