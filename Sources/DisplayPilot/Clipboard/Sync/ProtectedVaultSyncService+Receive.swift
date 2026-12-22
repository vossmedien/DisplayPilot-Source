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
            guard removed.contains(name), journal.entries[id]?.isEvicted != true else { continue }
            journal.entries[id]?.isPending = true
            journal.entries[id]?.transportRevision = nil
            journal.entries[id]?.transportMetadata = nil
            try await saveJournal(journal)
        }
    }

    /// Skips records that can never be read. If not one can be decrypted the key
    /// is missing or wrong: throws, so nothing gets acknowledged.
    func receive(
        _ records: [ClipboardSyncPulledRecord],
        journal: inout ProtectedVaultSyncJournal,
        operation: UInt64
    ) async throws -> Bool {
        var unreadable = ClipboardUnreadableRecords()
        var appliedRemote = false
        for pulled in records {
            try validate(operation)
            let payload: ClipboardSyncPayload
            do {
                payload = try await crypto.open(pulled.record)
            } catch {
                try unreadable.skip(pulled.record, after: error, decrypted: false)
                continue
            }
            unreadable.noteDecrypted()
            do {
                if try await receive(pulled, payload: payload, journal: &journal, operation: operation) {
                    appliedRemote = true
                }
            } catch {
                try unreadable.skip(pulled.record, after: error, decrypted: true)
            }
        }
        try unreadable.finish()
        return appliedRemote
    }

    private func receive(
        _ pulled: ClipboardSyncPulledRecord,
        payload: ClipboardSyncPayload,
        journal: inout ProtectedVaultSyncJournal,
        operation: UInt64
    ) async throws -> Bool {
        guard pulled.record.entityKind == .protectedVaultRecord else {
            throw ClipboardSyncError.invalidPayload
        }
        try validate(operation)
        guard payload.entityKind == .protectedVaultRecord,
              !payload.entityIdentifier.isEmpty,
              payload.entityIdentifier.utf8.count <= 128 else {
            throw ClipboardSyncError.invalidPayload
        }
        let id = payload.entityIdentifier
        let old = journal.entries[id]
        if let old, old.version.isNewer(than: payload.syncVersion) {
            journal.entries[id]?.isPending = old.isEvicted != true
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
                let value: ProtectedVaultSyncRecord
                do { value = try PropertyListDecoder().decode(ProtectedVaultSyncRecord.self, from: body) }
                catch { throw ClipboardSyncError.invalidPayload }
                let application = try await vault.applySyncedRecord(value.localRecord(expectedID: id))
                guard let applied = application.sealedDigest else {
                    if let old, !old.isDeleted, old.isEvicted != true {
                        // The older local copy stays and must not overwrite the newer one.
                        journal.entries[id]?.isPending = false
                    } else {
                        journal.entries[id] = .init(
                            version: payload.syncVersion, sealedDigest: nil,
                            isDeleted: false, isPending: false,
                            transportRevision: pulled.transportRevision, isEvicted: true
                        )
                    }
                    try await saveJournal(journal)
                    return false
                }
                digest = applied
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
