import Foundation

extension ProtectedVaultSyncService {
    func handleExternallyDeletedRecords(
        _ recordNames: [String],
        journal: inout ProtectedVaultSyncJournal,
        operation: UInt64
    ) async throws {
        let removed = Set(recordNames)
        guard !removed.isEmpty else { return }
        for id in journal.entries.keys.sorted() {
            try validate(operation)
            let name = try await crypto.recordName(
                entityKind: .protectedVaultRecord,
                entityIdentifier: id
            )
            guard removed.contains(name) else { continue }
            journal.entries[id]?.isPending = true
            journal.entries[id]?.transportRevision = nil
            journal.entries[id]?.transportMetadata = nil
            try await saveJournal(journal)
        }
    }

    func receive(
        _ pulled: ClipboardSyncPulledRecord,
        journal: inout ProtectedVaultSyncJournal,
        operation: UInt64
    ) async throws -> Bool {
        guard pulled.record.entityKind == .protectedVaultRecord else {
            throw ClipboardSyncError.invalidPayload
        }
        let payload = try await crypto.open(pulled.record)
        try validate(operation)
        guard payload.entityKind == .protectedVaultRecord,
              !payload.entityIdentifier.isEmpty,
              payload.entityIdentifier.utf8.count <= 128 else {
            throw ClipboardSyncError.invalidPayload
        }
        let id = payload.entityIdentifier
        let old = journal.entries[id]
        if let old, old.version.isNewer(than: payload.syncVersion) {
            journal.entries[id]?.isPending = true
            journal.entries[id]?.transportRevision = pulled.transportRevision
            journal.entries[id]?.transportMetadata = pulled.transportMetadata
            try await saveJournal(journal)
            return false
        }
        let appliesContent = old?.version != payload.syncVersion
        if appliesContent {
            let digest: Data?
            if let body = payload.body {
                guard body.count <= 900_000 else { throw ClipboardSyncError.invalidPayload }
                let value = try PropertyListDecoder().decode(ProtectedVaultSyncRecord.self, from: body)
                digest = try await vault.applySyncedRecord(value.localRecord(expectedID: id))
            } else {
                try await vault.applySyncedDeletion(id: id)
                digest = nil
            }
            try validate(operation)
            journal.entries[id] = .init(
                version: payload.syncVersion,
                sealedDigest: digest,
                isDeleted: payload.isDeleted,
                isPending: false,
                transportRevision: pulled.transportRevision,
                transportMetadata: pulled.transportMetadata
            )
        } else {
            journal.entries[id]?.isPending = false
            journal.entries[id]?.transportRevision = pulled.transportRevision
            journal.entries[id]?.transportMetadata = pulled.transportMetadata
        }
        try await saveJournal(journal)
        try await repository.acknowledgeSyncChange(ClipboardSyncAcknowledgement(
            queueIdentifiers: [],
            ledgerEntry: ClipboardSyncLedgerEntry(
                scope: transport.scope,
                recordName: pulled.record.recordName,
                entityKind: .protectedVaultRecord,
                entityIdentifier: id,
                syncVersion: payload.syncVersion,
                isDeleted: payload.isDeleted,
                transportRevision: pulled.transportRevision,
                transportMetadata: pulled.transportMetadata,
                contentDigest: nil,
                updatedAt: Date()
            )
        ))
        return appliesContent
    }
}
