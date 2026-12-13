import Foundation

enum ClipboardDatabaseSchema {
    static let currentVersion = 8

    static func migrate(_ connection: ClipboardSQLiteConnection) throws {
        var version = try connection.scalarInt("PRAGMA user_version", operation: "read schema version")
        guard version <= currentVersion else { throw ClipboardDatabaseError.unsupportedSchema(version) }
        if version == 0 {
            try createVersionOne(connection)
            version = 1
        }
        if version == 1 {
            try migrateToVersionTwo(connection)
            version = 2
        }
        if version == 2 {
            try migrateToVersionThree(connection)
            version = 3
        }
        if version == 3 {
            try migrateToVersionFour(connection)
            version = 4
        }
        if version == 4 {
            try migrateToVersionFive(connection)
            version = 5
        }
        if version == 5 {
            try migrateToVersionSix(connection)
            version = 6
        }
        if version == 6 {
            try migrateToVersionSeven(connection)
            version = 7
        }
        if version == 7 { try migrateToVersionEight(connection) }
    }

    private static func migrateToVersionTwo(_ connection: ClipboardSQLiteConnection) throws {
        try connection.transaction {
            try connection.execute(collectionItemsTable, operation: "create collection memberships")
            try connection.execute(collectionIndexes, operation: "create collection indexes")
            try connection.execute("PRAGMA user_version = 2", operation: "write schema version")
        }
    }

    private static func migrateToVersionThree(_ connection: ClipboardSQLiteConnection) throws {
        try connection.transaction {
            try connection.execute(stacksTable, operation: "create clipboard stacks")
            try connection.execute("PRAGMA user_version = 3", operation: "write schema version")
        }
    }

    private static func migrateToVersionFour(_ connection: ClipboardSQLiteConnection) throws {
        try connection.transaction {
            try connection.execute(
                "ALTER TABLE clipboard_sync_changes ADD COLUMN logical_clock INTEGER NOT NULL DEFAULT 0",
                operation: "add sync logical clock"
            )
            try connection.execute(
                "UPDATE clipboard_sync_changes SET logical_clock = id WHERE logical_clock = 0",
                operation: "backfill sync logical clock"
            )
            try connection.execute(syncLedgerTable, operation: "create clipboard sync ledger")
            try connection.execute(syncMetadataTable, operation: "create clipboard sync metadata")
            try connection.execute(syncLedgerIndexes, operation: "create clipboard sync ledger indexes")
            try connection.execute(
                "INSERT OR REPLACE INTO clipboard_sync_metadata(key, value) SELECT 'logicalClock', CAST(COALESCE(MAX(logical_clock), 0) AS TEXT) FROM clipboard_sync_changes",
                operation: "initialize sync logical clock"
            )
            try connection.execute("PRAGMA user_version = 4", operation: "write schema version")
        }
    }

    private static func migrateToVersionFive(_ connection: ClipboardSQLiteConnection) throws {
        try connection.transaction {
            try connection.execute(
                "ALTER TABLE clipboard_sync_ledger ADD COLUMN cloud_system_fields BLOB",
                operation: "add CloudKit system fields"
            )
            try connection.execute("PRAGMA user_version = 5", operation: "write schema version")
        }
    }

    private static func migrateToVersionSix(_ connection: ClipboardSQLiteConnection) throws {
        try connection.transaction {
            try connection.execute(
                "ALTER TABLE clipboard_sync_ledger ADD COLUMN local_entity_id TEXT",
                operation: "add local sync entity mapping"
            )
            try connection.execute(
                "CREATE INDEX clipboard_sync_ledger_local_entity_idx ON clipboard_sync_ledger(entity_type, local_entity_id, is_deleted)",
                operation: "index local sync entity mapping"
            )
            try connection.execute("PRAGMA user_version = 6", operation: "write schema version")
        }
    }

    private static func createVersionOne(_ connection: ClipboardSQLiteConnection) throws {
        try connection.transaction {
            try connection.execute(itemsTable, operation: "create clipboard items")
            try connection.execute(tokensTable, operation: "create search tokens")
            try connection.execute(blobsTable, operation: "create blob references")
            try connection.execute(libraryTables, operation: "create clipboard library")
            try connection.execute(indexes, operation: "create clipboard indexes")
            try connection.execute("PRAGMA user_version = 1", operation: "write schema version")
        }
    }

    private static let itemsTable = """
    CREATE TABLE clipboard_items (
        id TEXT PRIMARY KEY NOT NULL,
        sequence INTEGER NOT NULL UNIQUE,
        occurred_at REAL NOT NULL,
        observed_at REAL NOT NULL,
        first_copied_at REAL NOT NULL,
        last_copied_at REAL NOT NULL,
        kind TEXT NOT NULL,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        copy_count INTEGER NOT NULL DEFAULT 1,
        fingerprint BLOB NOT NULL UNIQUE,
        encrypted_payload BLOB NOT NULL,
        storage_bytes INTEGER NOT NULL,
        updated_at REAL NOT NULL
    )
    """

    private static let tokensTable = """
    CREATE TABLE clipboard_search_tokens (
        item_id TEXT NOT NULL REFERENCES clipboard_items(id) ON DELETE CASCADE,
        token BLOB NOT NULL,
        PRIMARY KEY (item_id, token)
    ) WITHOUT ROWID
    """

    private static let blobsTable = """
    CREATE TABLE clipboard_item_blobs (
        item_id TEXT NOT NULL REFERENCES clipboard_items(id) ON DELETE CASCADE,
        representation_id TEXT NOT NULL,
        blob_identifier TEXT NOT NULL,
        encrypted_bytes INTEGER NOT NULL,
        PRIMARY KEY (item_id, representation_id)
    ) WITHOUT ROWID
    """

    private static let libraryTables = """
    CREATE TABLE clipboard_collections (id TEXT PRIMARY KEY, encrypted_payload BLOB NOT NULL, updated_at REAL NOT NULL);
    CREATE TABLE clipboard_smart_collections (id TEXT PRIMARY KEY, encrypted_payload BLOB NOT NULL, updated_at REAL NOT NULL);
    CREATE TABLE clipboard_snippets (id TEXT PRIMARY KEY, encrypted_payload BLOB NOT NULL, updated_at REAL NOT NULL);
    CREATE TABLE clipboard_sync_changes (id INTEGER PRIMARY KEY AUTOINCREMENT, entity_id TEXT NOT NULL, entity_type TEXT NOT NULL, operation TEXT NOT NULL, created_at REAL NOT NULL);
    """

    private static let collectionItemsTable = """
    CREATE TABLE clipboard_collection_items (
        collection_id TEXT NOT NULL REFERENCES clipboard_collections(id) ON DELETE CASCADE,
        item_id TEXT NOT NULL REFERENCES clipboard_items(id) ON DELETE CASCADE,
        added_at REAL NOT NULL,
        PRIMARY KEY (collection_id, item_id)
    ) WITHOUT ROWID
    """

    private static let stacksTable = """
    CREATE TABLE clipboard_stacks (
        id TEXT PRIMARY KEY NOT NULL,
        encrypted_payload BLOB NOT NULL,
        updated_at REAL NOT NULL
    )
    """

    private static let syncLedgerTable = """
    CREATE TABLE clipboard_sync_ledger (
        record_name TEXT PRIMARY KEY NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id TEXT NOT NULL,
        modified_at REAL NOT NULL,
        logical_clock INTEGER NOT NULL,
        origin_device_id TEXT NOT NULL,
        is_deleted INTEGER NOT NULL,
        cloud_change_tag TEXT,
        content_digest BLOB,
        updated_at REAL NOT NULL
    )
    """

    private static let syncMetadataTable = """
    CREATE TABLE clipboard_sync_metadata (
        key TEXT PRIMARY KEY NOT NULL,
        value BLOB NOT NULL
    )
    """

    private static let syncLedgerIndexes = """
    CREATE UNIQUE INDEX clipboard_sync_ledger_entity_idx ON clipboard_sync_ledger(entity_type, entity_id);
    CREATE INDEX clipboard_sync_ledger_tombstone_idx ON clipboard_sync_ledger(is_deleted, updated_at);
    """

    private static let collectionIndexes = """
    CREATE INDEX clipboard_collection_items_item_idx ON clipboard_collection_items(item_id, collection_id);
    CREATE INDEX clipboard_sync_changes_entity_idx ON clipboard_sync_changes(entity_type, entity_id, id);
    """

    private static let indexes = """
    CREATE INDEX clipboard_items_sequence_idx ON clipboard_items(sequence DESC);
    CREATE INDEX clipboard_items_retention_idx ON clipboard_items(is_pinned, last_copied_at ASC);
    CREATE INDEX clipboard_search_token_idx ON clipboard_search_tokens(token, item_id);
    """
}
