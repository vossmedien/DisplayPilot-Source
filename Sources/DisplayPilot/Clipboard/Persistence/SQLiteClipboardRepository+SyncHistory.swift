import Foundation

extension SQLiteClipboardRepository {
    func applyRemoteHistoryPayload(
        _ payload: ClipboardSyncPayload,
        scope: ClipboardSyncScope,
        recordName: String,
        transportRevision: String?,
        transportMetadata: Data?,
        contentDigest: Data?,
        localDeviceIdentifier: String
    ) async throws -> ClipboardRemoteApplyOutcome {
        let connection = try preparedConnection()
        if let localVersion = try strongestLocalSyncVersion(
            scope: scope,
            kind: .historyItem,
            identifier: payload.entityIdentifier,
            localDeviceIdentifier: localDeviceIdentifier,
            connection: connection
        ) {
            if localVersion == payload.syncVersion {
                try recordUnchangedRemoteHistoryPayload(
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
                try await mergeNameFromOlderRemote(payload, scope: scope, recordName: recordName)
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

        let localIdentifier: String?
        if let body = payload.body {
            guard body.count <= 250 * 1_024 * 1_024 else { throw ClipboardSyncError.invalidPayload }
            let item: ClipboardItem
            do { item = try PropertyListDecoder().decode(ClipboardItem.self, from: body) }
            catch { throw ClipboardSyncError.invalidPayload }
            guard item.id == payload.entityIdentifier else { throw ClipboardSyncError.metadataMismatch }
            appliesRemoteHistory = true
            defer { appliesRemoteHistory = false }
            localIdentifier = try await mergeRemoteHistoryItem(item)
        } else {
            let existing = try syncLedgerEntry(scope: scope, recordName: recordName)
            localIdentifier = existing?.localEntityIdentifier ?? payload.entityIdentifier
            if let localIdentifier,
               try shouldDeleteMappedHistoryItem(
                   scope: scope,
                   localIdentifier: localIdentifier,
                   excludingRecordName: recordName,
                   connection: connection
               ) {
                appliesRemoteHistory = true
                defer { appliesRemoteHistory = false }
                _ = try await deleteItemsSerialized(ids: [localIdentifier])
            }
        }

        let ledger = ClipboardSyncLedgerEntry(
            scope: scope,
            recordName: recordName,
            entityKind: .historyItem,
            entityIdentifier: payload.entityIdentifier,
            localEntityIdentifier: localIdentifier,
            syncVersion: payload.syncVersion,
            isDeleted: payload.isDeleted,
            transportRevision: transportRevision,
            transportMetadata: transportMetadata,
            contentDigest: contentDigest,
            updatedAt: Date()
        )
        try connection.transaction {
            try deletePendingSyncChanges(
                scope: scope,
                kind: .historyItem,
                identifier: payload.entityIdentifier,
                connection: connection
            )
            try advanceSyncLogicalClock(toAtLeast: payload.syncVersion.logicalClock, connection: connection)
            try upsertSyncLedgerEntry(ledger, connection: connection)
            try recordSyncChange(
                id: payload.isDeleted
                    ? payload.entityIdentifier
                    : localIdentifier ?? payload.entityIdentifier,
                kind: .historyItem,
                operation: payload.isDeleted ? "delete" : "upsert",
                connection: connection,
                excludingScope: scope
            )
        }
        return .applied
    }

    private func mergeRemoteHistoryItem(_ remote: ClipboardItem) async throws -> String {
        let connection = try preparedConnection()
        let fingerprint = try await fingerprint(for: remote)
        let matchingIdentifier = try itemID(forFingerprint: fingerprint, connection: connection)
        let existingByIdentifier = try await item(id: remote.id)
        if let existingByIdentifier,
           matchingIdentifier != existingByIdentifier.id,
           ClipboardContentIdentity().digest(for: existingByIdentifier)
            != ClipboardContentIdentity().digest(for: remote) {
            throw ClipboardSyncError.metadataMismatch
        }
        let nextSequence = try maximumSequence(connection: connection) + 1
        var persistedMatches: [ClipboardItem] = []
        if let matchingIdentifier,
           let matchingItem = try await item(id: matchingIdentifier) {
            persistedMatches.append(matchingItem)
        }
        if let existingByIdentifier,
           !persistedMatches.contains(where: { $0.id == existingByIdentifier.id }) {
            persistedMatches.append(existingByIdentifier)
        }

        guard !persistedMatches.isEmpty else {
            var inserted = remote
            inserted.sequence = nextSequence
            inserted.copyCount = max(remote.copyCount, 1)
            try await persist(inserted, fingerprint: fingerprint, connection: connection)
            return inserted.id
        }

        let survivorID = stableSurvivor(in: persistedMatches).id
        var merged = mergeExisting(persistedMatches, survivorID: survivorID)
        merged.customName = ClipboardItemName.newest(persistedMatches.map(\.customName) + [remote.customName])
        let remoteWins = remoteHistoryEventWins(remote, over: merged)
        merged.firstCopiedAt = min(merged.firstCopiedAt, remote.firstCopiedAt)
        merged.lastCopiedAt = max(merged.lastCopiedAt, remote.lastCopiedAt)
        merged.copyCount = max(merged.copyCount, remote.copyCount)
        let distinctPersisted = persistedMatches.filter { $0.id != remote.id }
        let collapsesDistinctEntity = !distinctPersisted.isEmpty
        let currentSemanticState = mergeExisting(
            distinctPersisted + [remote],
            survivorID: stableSurvivor(in: distinctPersisted + [remote]).id
        )
        if collapsesDistinctEntity {
            merged.classifications = currentSemanticState.classifications
            merged.collectionIDs = currentSemanticState.collectionIDs
            merged.isPinned = currentSemanticState.isPinned
            merged.title = currentSemanticState.title
            merged.ocrText = currentSemanticState.ocrText
        } else {
            // A newer version of the same entity is authoritative for mutable
            // organization and enrichment state, including removals and clears.
            merged.classifications = remote.classifications
            merged.collectionIDs = remote.collectionIDs
            merged.isPinned = remote.isPinned
            merged.title = remote.title
            merged.ocrText = remote.ocrText
        }
        if remoteWins {
            merged.kind = remote.kind
            merged.representations = remote.representations
            merged.source = remote.source
            merged.occurredAt = remote.occurredAt
            merged.observedAt = remote.observedAt
            merged.sequence = nextSequence
        }
        let duplicateIdentifiers = Set(persistedMatches.map(\.id))
            .subtracting([merged.id])
        try await persist(
            merged,
            fingerprint: fingerprint,
            removingDuplicateIDs: duplicateIdentifiers,
            connection: connection
        )
        return merged.id
    }

    private func remoteHistoryEventWins(
        _ remote: ClipboardItem,
        over local: ClipboardItem
    ) -> Bool {
        if remote.lastCopiedAt != local.lastCopiedAt {
            return remote.lastCopiedAt > local.lastCopiedAt
        }
        if remote.observedAt != local.observedAt {
            return remote.observedAt > local.observedAt
        }
        let remoteKey = [
            remote.source.deviceIdentifier,
            remote.source.bundleIdentifier ?? "",
            remote.id
        ].joined(separator: "|")
        let localKey = [
            local.source.deviceIdentifier,
            local.source.bundleIdentifier ?? "",
            local.id
        ].joined(separator: "|")
        return remoteKey > localKey
    }
}
