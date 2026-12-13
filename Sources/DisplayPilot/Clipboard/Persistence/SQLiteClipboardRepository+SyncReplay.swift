import Foundation

extension SQLiteClipboardRepository {
    func recordServerTransportForPendingLocalChange(
        _ payload: ClipboardSyncPayload,
        scope: ClipboardSyncScope,
        recordName: String,
        transportRevision: String?,
        transportMetadata: Data?,
        contentDigest: Data?,
        connection: ClipboardSQLiteConnection
    ) throws {
        let pending = try connection.statement(
            "SELECT 1 FROM clipboard_sync_scope_changes WHERE scope_id = ? AND entity_type = ? AND entity_id = ? LIMIT 1",
            operation: "check pending local sync change before transport refresh"
        )
        try pending.bind(scope.storageIdentifier, at: 1)
        try pending.bind(payload.entityKind.rawValue, at: 2)
        try pending.bind(payload.entityIdentifier, at: 3)
        guard try pending.step() else { return }
        let previous = try syncLedgerEntry(scope: scope, recordName: recordName)
        let ledger = ClipboardSyncLedgerEntry(
            scope: scope,
            recordName: recordName,
            entityKind: payload.entityKind,
            entityIdentifier: payload.entityIdentifier,
            localEntityIdentifier: previous?.localEntityIdentifier,
            syncVersion: payload.syncVersion,
            isDeleted: payload.isDeleted,
            transportRevision: transportRevision,
            transportMetadata: transportMetadata,
            contentDigest: contentDigest,
            updatedAt: Date()
        )
        try connection.transaction {
            try advanceSyncLogicalClock(toAtLeast: payload.syncVersion.logicalClock, connection: connection)
            try upsertSyncLedgerEntry(ledger, connection: connection)
        }
    }

    func recordUnchangedRemoteHistoryPayload(
        _ payload: ClipboardSyncPayload,
        scope: ClipboardSyncScope,
        recordName: String,
        transportRevision: String?,
        transportMetadata: Data?,
        contentDigest: Data?,
        connection: ClipboardSQLiteConnection
    ) throws {
        let existing = try syncLedgerEntry(scope: scope, recordName: recordName)
        let ledger = ClipboardSyncLedgerEntry(
            scope: scope,
            recordName: recordName,
            entityKind: .historyItem,
            entityIdentifier: payload.entityIdentifier,
            localEntityIdentifier: existing?.localEntityIdentifier ?? payload.entityIdentifier,
            syncVersion: payload.syncVersion,
            isDeleted: payload.isDeleted,
            transportRevision: transportRevision,
            transportMetadata: transportMetadata,
            contentDigest: contentDigest,
            updatedAt: Date()
        )
        try recordUnchangedRemotePayload(ledger, payload: payload, connection: connection)
    }

    func recordUnchangedRemoteLibraryPayload(
        _ payload: ClipboardSyncPayload,
        scope: ClipboardSyncScope,
        recordName: String,
        transportRevision: String?,
        transportMetadata: Data?,
        contentDigest: Data?,
        connection: ClipboardSQLiteConnection
    ) throws {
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
        try recordUnchangedRemotePayload(ledger, payload: payload, connection: connection)
    }

    private func recordUnchangedRemotePayload(
        _ ledger: ClipboardSyncLedgerEntry,
        payload: ClipboardSyncPayload,
        connection: ClipboardSQLiteConnection
    ) throws {
        try connection.transaction {
            try deletePendingSyncChanges(
                scope: ledger.scope,
                kind: payload.entityKind,
                identifier: payload.entityIdentifier,
                connection: connection
            )
            try advanceSyncLogicalClock(toAtLeast: payload.syncVersion.logicalClock, connection: connection)
            try upsertSyncLedgerEntry(ledger, connection: connection)
        }
    }
}
