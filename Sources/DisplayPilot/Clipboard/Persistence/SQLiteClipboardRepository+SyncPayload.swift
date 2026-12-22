import Foundation

extension SQLiteClipboardRepository {
    func syncBody(kind: ClipboardSyncEntityKind, identifier: String) async throws -> Data? {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        switch kind {
        case .collection:
            guard var value = try await collections().first(where: { $0.id == identifier }) else { return nil }
            value.isSharedWithMCP = false
            return try encoder.encode(value)
        case .smartCollection:
            guard let value = try await smartCollections().first(where: { $0.id == identifier }) else { return nil }
            return try encoder.encode(value)
        case .snippet:
            guard var value = try await snippets().first(where: { $0.id == identifier }) else { return nil }
            value.isExpansionEnabled = false
            return try encoder.encode(value)
        case .historyItem:
            guard let value = try await item(id: identifier) else { return nil }
            return try encoder.encode(value)
        case .device, .handoff, .protectedVaultRecord:
            return nil
        }
    }

    /// Marks a damaged remote body apart from local decoding failures, which must abort the pull.
    private static func decodeRemoteBody<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do { return try PropertyListDecoder().decode(type, from: data) }
        catch { throw ClipboardSyncError.invalidPayload }
    }

    func encryptedRemoteLibraryPayload(
        _ payload: ClipboardSyncPayload,
        kind: ClipboardLibraryEntityKind
    ) async throws -> Data? {
        guard let body = payload.body else { return nil }
        guard body.count <= 2_097_152 else { throw ClipboardSyncError.invalidPayload }
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let localBody: Data
        switch kind {
        case .collection:
            var value = try Self.decodeRemoteBody(ClipboardCollection.self, from: body)
            guard value.id == payload.entityIdentifier else { throw ClipboardSyncError.metadataMismatch }
            let localPermission = try await collections().first(where: { $0.id == value.id })?.isSharedWithMCP ?? false
            value.isSharedWithMCP = localPermission
            localBody = try encoder.encode(value)
        case .smartCollection:
            let value = try Self.decodeRemoteBody(SmartCollectionRule.self, from: body)
            guard value.id == payload.entityIdentifier else { throw ClipboardSyncError.metadataMismatch }
            localBody = try encoder.encode(value)
        case .snippet:
            var value = try Self.decodeRemoteBody(ClipboardSnippet.self, from: body)
            guard value.id == payload.entityIdentifier else { throw ClipboardSyncError.metadataMismatch }
            let localExpansion = try await snippets().first(where: { $0.id == value.id })?.isExpansionEnabled ?? false
            value.isExpansionEnabled = localExpansion
            localBody = try encoder.encode(value)
        }
        return try await crypto.seal(
            localBody,
            purpose: .library,
            authenticatedContext: libraryContext(kind: kind, id: payload.entityIdentifier)
        )
    }

    func strongestLocalSyncVersion(
        scope: ClipboardSyncScope,
        kind: ClipboardSyncEntityKind,
        identifier: String,
        localDeviceIdentifier: String,
        connection: ClipboardSQLiteConnection
    ) throws -> ClipboardSyncVersion? {
        var versions: [ClipboardSyncVersion] = []
        let ledgerStatement = try connection.statement(
            """
            SELECT modified_at, logical_clock, origin_device_id
            FROM clipboard_sync_scope_ledger
            WHERE scope_id = ? AND entity_type = ? AND entity_id = ? LIMIT 1
            """,
            operation: "read local clipboard sync version"
        )
        try ledgerStatement.bind(scope.storageIdentifier, at: 1)
        try ledgerStatement.bind(kind.rawValue, at: 2)
        try ledgerStatement.bind(identifier, at: 3)
        if try ledgerStatement.step(), let origin = ledgerStatement.text(at: 2) {
            versions.append(ClipboardSyncVersion(
                modifiedAt: Date(timeIntervalSince1970: ledgerStatement.double(at: 0)),
                logicalClock: ledgerStatement.int64(at: 1),
                originDeviceIdentifier: origin
            ))
        }
        let queueStatement = try connection.statement(
            """
            SELECT created_at, logical_clock FROM clipboard_sync_scope_changes
            WHERE scope_id = ? AND entity_type = ? AND entity_id = ? ORDER BY id DESC LIMIT 1
            """,
            operation: "read pending local clipboard sync version"
        )
        try queueStatement.bind(scope.storageIdentifier, at: 1)
        try queueStatement.bind(kind.rawValue, at: 2)
        try queueStatement.bind(identifier, at: 3)
        if try queueStatement.step() {
            versions.append(ClipboardSyncVersion(
                modifiedAt: Date(timeIntervalSince1970: queueStatement.double(at: 0)),
                logicalClock: queueStatement.int64(at: 1),
                originDeviceIdentifier: localDeviceIdentifier
            ))
        }
        return versions.max { lhs, rhs in rhs.isNewer(than: lhs) }
    }
}
