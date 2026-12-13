import Foundation

extension SQLiteClipboardRepository {
    func libraryEntities<Entity: Codable & Identifiable>(
        _ kind: ClipboardLibraryEntityKind,
        as _: Entity.Type
    ) async throws -> [Entity] where Entity.ID == String {
        let connection = try preparedConnection()
        let statement = try connection.statement(
            "SELECT id, encrypted_payload FROM \(kind.tableName) ORDER BY updated_at DESC",
            operation: "read \(kind.logName)"
        )
        var rows: [(String, Data)] = []
        while try statement.step() {
            guard let id = statement.text(at: 0) else { throw ClipboardDatabaseError.corrupt }
            rows.append((id, statement.data(at: 1)))
        }
        var entities: [Entity] = []
        entities.reserveCapacity(rows.count)
        for (id, encrypted) in rows {
            do {
                let data = try await crypto.open(
                    encrypted,
                    purpose: .library,
                    authenticatedContext: libraryContext(kind: kind, id: id)
                )
                let entity = try PropertyListDecoder().decode(Entity.self, from: data)
                guard entity.id == id else { throw ClipboardDatabaseError.corrupt }
                entities.append(entity)
            } catch where Self.isUnreadableRecordError(error) {
                // A collection, snippet or stack sealed with another Mac's key
                // must not hide every readable one.
                continue
            }
        }
        return entities
    }

    func saveLibraryEntity<Entity: Encodable & Identifiable>(
        _ entity: Entity,
        kind: ClipboardLibraryEntityKind,
        updatedAt: Date,
        recordsSyncChange: Bool = true
    ) async throws where Entity.ID == String {
        let connection = try preparedConnection()
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let encoded = try encoder.encode(entity)
        guard encoded.count <= 2_097_152 else { throw ClipboardLibraryError.oversizedSnippet }
        let encrypted = try await crypto.seal(
            encoded,
            purpose: .library,
            authenticatedContext: libraryContext(kind: kind, id: entity.id)
        )
        try Task.checkCancellation()
        try connection.transaction {
            let statement = try connection.statement(
                """
                INSERT INTO \(kind.tableName)(id, encrypted_payload, updated_at) VALUES(?, ?, ?)
                ON CONFLICT(id) DO UPDATE SET encrypted_payload=excluded.encrypted_payload, updated_at=excluded.updated_at
                """,
                operation: "save \(kind.logName)"
            )
            try statement.bind(entity.id, at: 1)
            try statement.bind(encrypted, at: 2)
            try statement.bind(updatedAt.timeIntervalSince1970, at: 3)
            _ = try statement.step()
            if recordsSyncChange {
                try recordSyncChange(
                    id: entity.id,
                    kind: kind.syncKind,
                    operation: "upsert",
                    connection: connection
                )
            }
        }
    }

    func deleteLibraryEntity(
        id: String,
        kind: ClipboardLibraryEntityKind,
        recordsSyncChange: Bool = true
    ) throws {
        try Task.checkCancellation()
        let connection = try preparedConnection()
        try connection.transaction {
            let statement = try connection.statement(
                "DELETE FROM \(kind.tableName) WHERE id = ?",
                operation: "delete \(kind.logName)"
            )
            try statement.bind(id, at: 1)
            _ = try statement.step()
            if recordsSyncChange {
                try recordSyncChange(id: id, kind: kind.syncKind, operation: "delete", connection: connection)
            }
        }
    }

    func libraryContext(kind: ClipboardLibraryEntityKind, id: String) -> Data {
        Data("library|\(kind.syncType)|\(id)|schema:1".utf8)
    }
}
