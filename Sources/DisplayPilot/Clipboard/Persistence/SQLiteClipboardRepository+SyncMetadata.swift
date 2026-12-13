import Foundation

extension SQLiteClipboardRepository {
    func syncMetadata(scope: ClipboardSyncScope, for key: String) throws -> Data? {
        let connection = try preparedConnection()
        let statement = try connection.statement(
            "SELECT value FROM clipboard_sync_scope_metadata WHERE scope_id = ? AND key = ? LIMIT 1",
            operation: "read scoped sync metadata"
        )
        try statement.bind(scope.storageIdentifier, at: 1)
        try statement.bind(key, at: 2)
        return try statement.step() ? statement.data(at: 0) : nil
    }

    func setSyncMetadataSerialized(_ value: Data?, scope: ClipboardSyncScope, for key: String) throws {
        let connection = try preparedConnection()
        if let value {
            let statement = try connection.statement(
                """
                INSERT INTO clipboard_sync_scope_metadata(scope_id, key, value) VALUES(?, ?, ?)
                ON CONFLICT(scope_id, key) DO UPDATE SET value=excluded.value
                """,
                operation: "write scoped sync metadata"
            )
            try statement.bind(scope.storageIdentifier, at: 1)
            try statement.bind(key, at: 2)
            try statement.bind(value, at: 3)
            _ = try statement.step()
        } else {
            let statement = try connection.statement(
                "DELETE FROM clipboard_sync_scope_metadata WHERE scope_id = ? AND key = ?",
                operation: "delete scoped sync metadata"
            )
            try statement.bind(scope.storageIdentifier, at: 1)
            try statement.bind(key, at: 2)
            _ = try statement.step()
        }
    }

    func markSyncRecordExternallyDeletedSerialized(scope: ClipboardSyncScope, recordName: String) throws {
        let connection = try preparedConnection()
        let statement = try connection.statement(
            """
            UPDATE clipboard_sync_scope_ledger
            SET transport_revision = NULL, transport_metadata = NULL, updated_at = ?
            WHERE scope_id = ? AND record_name = ?
            """,
            operation: "clear externally deleted transport metadata"
        )
        try statement.bind(Date().timeIntervalSince1970, at: 1)
        try statement.bind(scope.storageIdentifier, at: 2)
        try statement.bind(recordName, at: 3)
        _ = try statement.step()
    }

    func nextSyncLogicalClock(connection: ClipboardSQLiteConnection) throws -> Int64 {
        let current = try currentSyncLogicalClock(connection: connection)
        let next = current == Int64.max ? Int64.max : current + 1
        try writeSyncLogicalClock(next, connection: connection)
        return next
    }

    func reserveSyncLogicalClockSerialized() throws -> Int64 {
        let connection = try preparedConnection()
        return try connection.transaction { try nextSyncLogicalClock(connection: connection) }
    }

    func advanceSyncLogicalClock(toAtLeast value: Int64, connection: ClipboardSQLiteConnection) throws {
        let current = try currentSyncLogicalClock(connection: connection)
        if value > current { try writeSyncLogicalClock(value, connection: connection) }
    }

    private func currentSyncLogicalClock(connection: ClipboardSQLiteConnection) throws -> Int64 {
        let statement = try connection.statement(
            "SELECT value FROM clipboard_sync_metadata WHERE key = 'logicalClock' LIMIT 1",
            operation: "read clipboard sync logical clock"
        )
        guard try statement.step() else { return 0 }
        return Int64(String(decoding: statement.data(at: 0), as: UTF8.self)) ?? 0
    }

    private func writeSyncLogicalClock(_ value: Int64, connection: ClipboardSQLiteConnection) throws {
        let statement = try connection.statement(
            """
            INSERT INTO clipboard_sync_metadata(key, value) VALUES('logicalClock', ?)
            ON CONFLICT(key) DO UPDATE SET value=excluded.value
            """,
            operation: "write clipboard sync logical clock"
        )
        try statement.bind(Data(String(value).utf8), at: 1)
        _ = try statement.step()
    }
}
