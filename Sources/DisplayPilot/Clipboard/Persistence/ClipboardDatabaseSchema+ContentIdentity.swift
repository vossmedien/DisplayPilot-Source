import Foundation

extension ClipboardDatabaseSchema {
    static func migrateToVersionEight(_ connection: ClipboardSQLiteConnection) throws {
        try connection.transaction {
            try connection.execute(
                """
                CREATE TABLE IF NOT EXISTS clipboard_repository_metadata (
                    key TEXT PRIMARY KEY NOT NULL,
                    value BLOB NOT NULL,
                    updated_at REAL NOT NULL
                )
                """,
                operation: "create clipboard repository metadata"
            )
            try connection.execute("PRAGMA user_version = 8", operation: "write schema version")
        }
    }
}
