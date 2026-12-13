import Foundation

extension ClipboardDatabaseSchema {
    static func migrateToVersionSeven(_ connection: ClipboardSQLiteConnection) throws {
        try connection.transaction {
            try connection.execute(scopesTable, operation: "create clipboard sync scopes")
            try connection.execute(scopeChangesTable, operation: "create scoped sync changes")
            try connection.execute(scopeLedgerTable, operation: "create scoped sync ledger")
            try connection.execute(scopeMetadataTable, operation: "create scoped sync metadata")
            try connection.execute(scopeIndexes, operation: "index scoped sync state")
            try migrateLegacySyncState(connection)
            try connection.execute("PRAGMA user_version = 7", operation: "write schema version")
        }
    }

    private static func migrateLegacySyncState(_ connection: ClipboardSQLiteConnection) throws {
        let scope = ClipboardSyncScope.iCloudPrivate.storageIdentifier
        try connection.execute(
            "INSERT OR IGNORE INTO clipboard_sync_scopes(scope_id, provider, includes_history, created_at) VALUES('\(scope)', 'iCloud', 0, strftime('%s','now'))",
            operation: "register legacy iCloud sync scope"
        )
        try connection.execute(
            """
            INSERT INTO clipboard_sync_scope_changes(scope_id, entity_id, entity_type, operation, created_at, logical_clock)
            SELECT '\(scope)', legacy.entity_id, legacy.entity_type, legacy.operation, legacy.created_at, legacy.logical_clock
            FROM clipboard_sync_changes AS legacy
            WHERE NOT EXISTS (
                SELECT 1 FROM clipboard_sync_scope_changes AS scoped
                WHERE scoped.scope_id = '\(scope)'
                  AND scoped.entity_id = legacy.entity_id
                  AND scoped.entity_type = legacy.entity_type
                  AND scoped.operation = legacy.operation
                  AND scoped.created_at = legacy.created_at
                  AND scoped.logical_clock = legacy.logical_clock
            )
            """,
            operation: "migrate legacy pending sync changes"
        )
        try connection.execute(
            """
            INSERT OR IGNORE INTO clipboard_sync_scope_ledger(
                scope_id, record_name, entity_type, entity_id, local_entity_id, modified_at,
                logical_clock, origin_device_id, is_deleted, transport_revision,
                transport_metadata, content_digest, updated_at
            )
            SELECT '\(scope)', record_name, entity_type, entity_id, local_entity_id, modified_at,
                   logical_clock, origin_device_id, is_deleted, cloud_change_tag,
                   cloud_system_fields, content_digest, updated_at
            FROM clipboard_sync_ledger
            """,
            operation: "migrate legacy sync ledger"
        )
        try connection.execute(
            """
            INSERT OR IGNORE INTO clipboard_sync_scope_metadata(scope_id, key, value)
            SELECT '\(scope)', key, value FROM clipboard_sync_metadata WHERE key != 'logicalClock'
            """,
            operation: "migrate legacy sync metadata"
        )
    }

    private static let scopesTable = """
    CREATE TABLE IF NOT EXISTS clipboard_sync_scopes (
        scope_id TEXT PRIMARY KEY NOT NULL,
        provider TEXT NOT NULL,
        includes_history INTEGER NOT NULL DEFAULT 0,
        created_at REAL NOT NULL
    )
    """

    private static let scopeChangesTable = """
    CREATE TABLE IF NOT EXISTS clipboard_sync_scope_changes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        scope_id TEXT NOT NULL REFERENCES clipboard_sync_scopes(scope_id) ON DELETE CASCADE,
        entity_id TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        operation TEXT NOT NULL,
        created_at REAL NOT NULL,
        logical_clock INTEGER NOT NULL
    )
    """

    private static let scopeLedgerTable = """
    CREATE TABLE IF NOT EXISTS clipboard_sync_scope_ledger (
        scope_id TEXT NOT NULL REFERENCES clipboard_sync_scopes(scope_id) ON DELETE CASCADE,
        record_name TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        local_entity_id TEXT,
        modified_at REAL NOT NULL,
        logical_clock INTEGER NOT NULL,
        origin_device_id TEXT NOT NULL,
        is_deleted INTEGER NOT NULL,
        transport_revision TEXT,
        transport_metadata BLOB,
        content_digest BLOB,
        updated_at REAL NOT NULL,
        PRIMARY KEY(scope_id, record_name)
    ) WITHOUT ROWID
    """

    private static let scopeMetadataTable = """
    CREATE TABLE IF NOT EXISTS clipboard_sync_scope_metadata (
        scope_id TEXT NOT NULL REFERENCES clipboard_sync_scopes(scope_id) ON DELETE CASCADE,
        key TEXT NOT NULL,
        value BLOB NOT NULL,
        PRIMARY KEY(scope_id, key)
    ) WITHOUT ROWID
    """

    private static let scopeIndexes = """
    CREATE INDEX IF NOT EXISTS clipboard_sync_scope_changes_order_idx ON clipboard_sync_scope_changes(scope_id, id);
    CREATE INDEX IF NOT EXISTS clipboard_sync_scope_changes_entity_idx ON clipboard_sync_scope_changes(scope_id, entity_type, entity_id, id);
    CREATE UNIQUE INDEX IF NOT EXISTS clipboard_sync_scope_ledger_entity_idx ON clipboard_sync_scope_ledger(scope_id, entity_type, entity_id);
    CREATE INDEX IF NOT EXISTS clipboard_sync_scope_tombstone_idx ON clipboard_sync_scope_ledger(scope_id, is_deleted, updated_at);
    """
}
