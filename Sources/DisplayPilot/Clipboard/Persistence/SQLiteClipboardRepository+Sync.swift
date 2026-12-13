import Foundation

extension SQLiteClipboardRepository: ClipboardSyncRepository {
    func pendingSyncChanges(
        scope: ClipboardSyncScope,
        originDeviceIdentifier: String,
        includesHistory: Bool,
        limit: Int
    ) async throws -> [ClipboardPendingSyncChange] {
        let connection = try preparedConnection()
        let statement = try connection.statement(
            """
            SELECT id, entity_id, entity_type, operation, created_at, logical_clock
            FROM clipboard_sync_scope_changes
            WHERE scope_id = ?
            ORDER BY id ASC
            """,
            operation: "read pending clipboard sync changes"
        )
        try statement.bind(scope.storageIdentifier, at: 1)
        var grouped: [SyncEntityKey: [SyncQueueRow]] = [:]
        while try statement.step() {
            guard let entityID = statement.text(at: 1),
                  let type = statement.text(at: 2),
                  let operation = statement.text(at: 3),
                  let kind = ClipboardSyncEntityKind(rawValue: type)
            else { throw ClipboardDatabaseError.corrupt }
            if kind == .historyItem && !includesHistory { continue }
            let key = SyncEntityKey(kind: kind, identifier: entityID)
            grouped[key, default: []].append(SyncQueueRow(
                id: statement.int64(at: 0),
                operation: operation,
                createdAt: Date(timeIntervalSince1970: statement.double(at: 4)),
                logicalClock: statement.int64(at: 5)
            ))
        }

        let boundedLimit = min(max(limit, 1), 500)
        let ordered = grouped.sorted { lhs, rhs in
            (lhs.value.last?.id ?? 0) < (rhs.value.last?.id ?? 0)
        }.prefix(boundedLimit)
        var result: [ClipboardPendingSyncChange] = []
        result.reserveCapacity(ordered.count)
        for (key, rows) in ordered {
            guard let latest = rows.last else { continue }
            let body = latest.operation == "delete"
                ? nil
                : try await syncBody(kind: key.kind, identifier: key.identifier)
            // A stale upsert can remain after an entity was removed outside the queue transaction.
            let effectiveBody = body
            let payload = ClipboardSyncPayload(
                entityKind: key.kind,
                entityIdentifier: key.identifier,
                syncVersion: ClipboardSyncVersion(
                    modifiedAt: latest.createdAt,
                    logicalClock: latest.logicalClock,
                    originDeviceIdentifier: originDeviceIdentifier
                ),
                body: effectiveBody
            )
            result.append(ClipboardPendingSyncChange(
                queueIdentifiers: rows.map(\.id),
                payload: payload
            ))
        }
        return result
    }

    func acknowledgeSyncChangeSerialized(_ acknowledgement: ClipboardSyncAcknowledgement) throws {
        let connection = try preparedConnection()
        try connection.transaction {
            try upsertSyncLedgerEntry(acknowledgement.ledgerEntry, connection: connection)
            try deleteSyncQueueRows(
                acknowledgement.queueIdentifiers,
                scope: acknowledgement.ledgerEntry.scope,
                connection: connection
            )
            try advanceSyncLogicalClock(
                toAtLeast: acknowledgement.ledgerEntry.syncVersion.logicalClock,
                connection: connection
            )
        }
    }

    func applyRemoteSyncPayload(
        _ payload: ClipboardSyncPayload,
        scope: ClipboardSyncScope,
        recordName: String,
        transportRevision: String?,
        transportMetadata: Data?,
        contentDigest: Data?,
        localDeviceIdentifier: String
    ) async throws -> ClipboardRemoteApplyOutcome {
        try await withSerializedMutation {
            try await applyRemoteSyncPayloadSerialized(
                payload,
                scope: scope,
                recordName: recordName,
                transportRevision: transportRevision,
                transportMetadata: transportMetadata,
                contentDigest: contentDigest,
                localDeviceIdentifier: localDeviceIdentifier
            )
        }
    }

    private func applyRemoteSyncPayloadSerialized(
        _ payload: ClipboardSyncPayload,
        scope: ClipboardSyncScope,
        recordName: String,
        transportRevision: String?,
        transportMetadata: Data?,
        contentDigest: Data?,
        localDeviceIdentifier: String
    ) async throws -> ClipboardRemoteApplyOutcome {
        guard payload.version == ClipboardSyncPayload.currentVersion else {
            throw ClipboardSyncError.unsupportedPayloadVersion(payload.version)
        }
        if payload.entityKind == .historyItem {
            return try await applyRemoteHistoryPayload(
                payload,
                scope: scope,
                recordName: recordName,
                transportRevision: transportRevision,
                transportMetadata: transportMetadata,
                contentDigest: contentDigest,
                localDeviceIdentifier: localDeviceIdentifier
            )
        }
        guard let libraryKind = ClipboardLibraryEntityKind(syncType: payload.entityKind.rawValue) else {
            throw ClipboardSyncError.invalidPayload
        }
        let connection = try preparedConnection()
        if let localVersion = try strongestLocalSyncVersion(
            scope: scope,
            kind: payload.entityKind,
            identifier: payload.entityIdentifier,
            localDeviceIdentifier: localDeviceIdentifier,
            connection: connection
        ) {
            if localVersion == payload.syncVersion {
                try recordUnchangedRemoteLibraryPayload(
                    payload,
                    scope: scope,
                    recordName: recordName,
                    transportRevision: transportRevision,
                    transportMetadata: transportMetadata,
                    contentDigest: contentDigest,
                    connection: connection
                )
                return .unchanged
            } else if localVersion.isNewer(than: payload.syncVersion) {
                try recordServerTransportForPendingLocalChange(
                    payload,
                    scope: scope,
                    recordName: recordName,
                    transportRevision: transportRevision,
                    transportMetadata: transportMetadata,
                    contentDigest: contentDigest,
                    connection: connection
                )
                return .ignoredOlderLocalVersion
            }
        }

        let encrypted = try await encryptedRemoteLibraryPayload(payload, kind: libraryKind)
        let ledger = ClipboardSyncLedgerEntry(
            scope: scope,
            recordName: recordName,
            entityKind: payload.entityKind,
            entityIdentifier: payload.entityIdentifier,
            syncVersion: payload.syncVersion,
            isDeleted: payload.isDeleted,
            transportRevision: transportRevision,
            transportMetadata: transportMetadata,
            contentDigest: contentDigest,
            updatedAt: Date()
        )
        try connection.transaction {
            if let encrypted {
                let statement = try connection.statement(
                    """
                    INSERT INTO \(libraryKind.tableName)(id, encrypted_payload, updated_at) VALUES(?, ?, ?)
                    ON CONFLICT(id) DO UPDATE SET encrypted_payload=excluded.encrypted_payload, updated_at=excluded.updated_at
                    """,
                    operation: "apply remote \(libraryKind.logName)"
                )
                try statement.bind(payload.entityIdentifier, at: 1)
                try statement.bind(encrypted, at: 2)
                try statement.bind(payload.syncVersion.modifiedAt.timeIntervalSince1970, at: 3)
                _ = try statement.step()
            } else {
                let statement = try connection.statement(
                    "DELETE FROM \(libraryKind.tableName) WHERE id = ?",
                    operation: "apply remote \(libraryKind.logName) deletion"
                )
                try statement.bind(payload.entityIdentifier, at: 1)
                _ = try statement.step()
            }
            try deletePendingSyncChanges(
                scope: scope,
                kind: payload.entityKind,
                identifier: payload.entityIdentifier,
                connection: connection
            )
            try advanceSyncLogicalClock(toAtLeast: payload.syncVersion.logicalClock, connection: connection)
            try upsertSyncLedgerEntry(ledger, connection: connection)
            try recordSyncChange(
                id: payload.entityIdentifier,
                kind: payload.entityKind,
                operation: payload.isDeleted ? "delete" : "upsert",
                connection: connection,
                excludingScope: scope
            )
        }
        return .applied
    }

}

struct SyncEntityKey: Hashable {
    var kind: ClipboardSyncEntityKind
    var identifier: String
}

struct SyncQueueRow {
    var id: Int64
    var operation: String
    var createdAt: Date
    var logicalClock: Int64
}
