import Foundation

extension SQLiteClipboardRepository {
    func setHistorySyncTrackingEnabledSerialized(_ enabled: Bool) throws {
        let connection = try preparedConnection()
        let statement = try connection.statement(
            "SELECT scope_id FROM clipboard_sync_scopes ORDER BY scope_id",
            operation: "read scopes for history sync setting"
        )
        var scopes: [ClipboardSyncScope] = []
        while try statement.step() {
            guard let value = statement.text(at: 0),
                  let scope = ClipboardSyncScope(storageIdentifier: value)
            else { throw ClipboardDatabaseError.corrupt }
            scopes.append(scope)
        }
        for scope in scopes where !scope.isProtectedVault {
            try setHistorySyncTrackingEnabledSerialized(enabled, scope: scope)
        }
        try refreshHistorySyncTrackingState(connection: connection)
    }

    func registerSyncScopeSerialized(_ scope: ClipboardSyncScope, includesHistory: Bool) throws {
        let connection = try preparedConnection()
        let existing = try syncScopeIncludesHistory(scope, connection: connection)
        if existing == nil {
            try connection.transaction {
                let insert = try connection.statement(
                    "INSERT INTO clipboard_sync_scopes(scope_id, provider, includes_history, created_at) VALUES(?, ?, ?, ?)",
                    operation: "register clipboard sync scope"
                )
                try insert.bind(scope.storageIdentifier, at: 1)
                try insert.bind(scope.provider.rawValue, at: 2)
                try insert.bind(includesHistory && !scope.isProtectedVault ? Int64(1) : Int64(0), at: 3)
                try insert.bind(Date().timeIntervalSince1970, at: 4)
                _ = try insert.step()
                if !scope.isProtectedVault {
                    try seedLibrarySyncChanges(scope: scope, connection: connection)
                    if includesHistory { try seedHistorySyncChanges(scope: scope, connection: connection) }
                }
            }
            try refreshHistorySyncTrackingState(connection: connection)
            return
        }
        if !scope.isProtectedVault {
            try setHistorySyncTrackingEnabledSerialized(includesHistory, scope: scope)
        }
    }

    func removeSyncScopeSerialized(_ scope: ClipboardSyncScope) throws {
        let connection = try preparedConnection()
        let statement = try connection.statement(
            "DELETE FROM clipboard_sync_scopes WHERE scope_id = ?",
            operation: "remove clipboard sync scope"
        )
        try statement.bind(scope.storageIdentifier, at: 1)
        _ = try statement.step()
        try refreshHistorySyncTrackingState(connection: connection)
    }

    func setHistorySyncTrackingEnabledSerialized(_ enabled: Bool, scope: ClipboardSyncScope) throws {
        guard !scope.isProtectedVault else { return }
        let connection = try preparedConnection()
        guard let current = try syncScopeIncludesHistory(scope, connection: connection), current != enabled else {
            try refreshHistorySyncTrackingState(connection: connection)
            return
        }
        try connection.transaction {
            let update = try connection.statement(
                "UPDATE clipboard_sync_scopes SET includes_history = ? WHERE scope_id = ?",
                operation: "update scoped history sync setting"
            )
            try update.bind(enabled ? Int64(1) : Int64(0), at: 1)
            try update.bind(scope.storageIdentifier, at: 2)
            _ = try update.step()
            if enabled {
                try seedHistorySyncChanges(scope: scope, connection: connection)
            } else {
                let delete = try connection.statement(
                    "DELETE FROM clipboard_sync_scope_changes WHERE scope_id = ? AND entity_type = ?",
                    operation: "clear scoped pending history sync"
                )
                try delete.bind(scope.storageIdentifier, at: 1)
                try delete.bind(ClipboardSyncEntityKind.historyItem.rawValue, at: 2)
                _ = try delete.step()
            }
        }
        try refreshHistorySyncTrackingState(connection: connection)
    }

    func insertSyncChange(
        scopeID: String,
        id: String,
        kind: ClipboardSyncEntityKind,
        operation: String,
        logicalClock: Int64,
        connection: ClipboardSQLiteConnection
    ) throws {
        let statement = try connection.statement(
            """
            INSERT INTO clipboard_sync_scope_changes(
                scope_id, entity_id, entity_type, operation, created_at, logical_clock
            ) VALUES(?, ?, ?, ?, ?, ?)
            """,
            operation: "record scoped clipboard sync change"
        )
        try statement.bind(scopeID, at: 1)
        try statement.bind(id, at: 2)
        try statement.bind(kind.rawValue, at: 3)
        try statement.bind(operation, at: 4)
        try statement.bind(Date().timeIntervalSince1970, at: 5)
        try statement.bind(logicalClock, at: 6)
        _ = try statement.step()
    }

    private func syncScopeIncludesHistory(
        _ scope: ClipboardSyncScope,
        connection: ClipboardSQLiteConnection
    ) throws -> Bool? {
        let statement = try connection.statement(
            "SELECT includes_history FROM clipboard_sync_scopes WHERE scope_id = ? LIMIT 1",
            operation: "read clipboard sync scope"
        )
        try statement.bind(scope.storageIdentifier, at: 1)
        return try statement.step() ? statement.int64(at: 0) != 0 : nil
    }

    func refreshHistorySyncTrackingState(connection: ClipboardSQLiteConnection) throws {
        tracksHistorySync = try connection.scalarInt(
            "SELECT EXISTS(SELECT 1 FROM clipboard_sync_scopes WHERE includes_history = 1)",
            operation: "read aggregate clipboard history sync state"
        ) != 0
    }

    private func seedLibrarySyncChanges(
        scope: ClipboardSyncScope,
        connection: ClipboardSQLiteConnection
    ) throws {
        let statement = try connection.statement(
            """
            SELECT id, 'collection' FROM clipboard_collections
            UNION ALL SELECT id, 'smartCollection' FROM clipboard_smart_collections
            UNION ALL SELECT id, 'snippet' FROM clipboard_snippets
            """,
            operation: "read library sync seed"
        )
        while try statement.step() {
            guard let id = statement.text(at: 0),
                  let rawKind = statement.text(at: 1),
                  let kind = ClipboardSyncEntityKind(rawValue: rawKind)
            else { throw ClipboardDatabaseError.corrupt }
            try insertSyncChange(
                scopeID: scope.storageIdentifier,
                id: id,
                kind: kind,
                operation: "upsert",
                logicalClock: try nextSyncLogicalClock(connection: connection),
                connection: connection
            )
        }
    }

    private func seedHistorySyncChanges(
        scope: ClipboardSyncScope,
        connection: ClipboardSQLiteConnection
    ) throws {
        let statement = try connection.statement(
            "SELECT id FROM clipboard_items ORDER BY sequence ASC",
            operation: "read history sync seed"
        )
        while try statement.step() {
            guard let id = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            try insertSyncChange(
                scopeID: scope.storageIdentifier,
                id: id,
                kind: .historyItem,
                operation: "upsert",
                logicalClock: try nextSyncLogicalClock(connection: connection),
                connection: connection
            )
        }
    }
}
