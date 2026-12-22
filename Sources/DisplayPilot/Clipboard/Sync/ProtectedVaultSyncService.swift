import Foundation

actor ProtectedVaultSyncService {
    let repository: any ClipboardRepositoryAccess
    let vault: SensitiveClipboardVaultService
    let crypto: any ClipboardSyncCryptographic
    let transport: any ClipboardSyncTransport
    let localDeviceIdentifier: String
    let keyEpoch: Int
    private var epoch: UInt64 = 0
    private var suspended = false

    init(
        repository: any ClipboardRepositoryAccess,
        vault: SensitiveClipboardVaultService,
        crypto: any ClipboardSyncCryptographic,
        transport: any ClipboardSyncTransport,
        localDeviceIdentifier: String,
        keyEpoch: Int = 1
    ) {
        self.repository = repository
        self.vault = vault
        self.crypto = crypto
        self.transport = transport
        self.localDeviceIdentifier = localDeviceIdentifier
        self.keyEpoch = keyEpoch
    }

    func prepare() async throws {
        let operation = try begin()
        guard transport.scope.isProtectedVault else { throw ClipboardSyncError.invalidPayload }
        try await repository.registerSyncScope(transport.scope, includesHistory: false)
        try validate(operation)
        try await transport.prepare()
        try validate(operation)
    }

    /// Called only after an explicit user-presence authentication, before opt-in.
    func seedAuthenticatedLocalRecords() async throws {
        let operation = try begin()
        try await repository.registerSyncScope(transport.scope, includesHistory: false)
        guard let snapshot = try await vault.syncSnapshotIfUnlocked() else {
            throw SensitiveClipboardVaultError.authenticationFailed
        }
        try validate(operation)
        var journal = try await loadJournal()
        try await rekeyJournalIfNeeded(&journal, operation: operation)
        try await reconcile(snapshot, journal: &journal, operation: operation)
    }

    /// Returns true when local edits must wait for the user to unlock the vault.
    func sync() async throws -> (awaitsUnlock: Bool, appliedRemote: Bool) {
        let operation = try begin()
        try await prepare()
        var journal = try await loadJournal()
        try await rekeyJournalIfNeeded(&journal, operation: operation)
        let snapshot = try await vault.syncSnapshotIfUnlocked()
        try validate(operation)
        if let snapshot {
            try await reconcile(snapshot, journal: &journal, operation: operation)
        }
        let batch = try await transport.pull()
        try validate(operation)
        let appliedRemote = try await receive(batch.records, journal: &journal, operation: operation)
        try await handleExternallyDeletedRecords(
            batch.externallyDeletedRecordNames,
            journal: &journal,
            operation: operation
        )
        try validate(operation)
        try await transport.acknowledgePull()
        try validate(operation)
        let available = Dictionary(uniqueKeysWithValues: (snapshot ?? []).map { ($0.record.id, $0.record) })
        let pending = journal.entries.filter { $0.value.isPending }
        var awaitsUnlock = false
        for (id, entry) in pending.sorted(by: { $0.key < $1.key }) {
            try validate(operation)
            guard let sealedDigests = try await vault.syncSealedDigests() else {
                awaitsUnlock = true
                continue
            }
            if entry.isDeleted ? sealedDigests[id] != nil : sealedDigests[id] != entry.sealedDigest {
                awaitsUnlock = true
                continue
            }
            if !entry.isDeleted, available[id] == nil {
                awaitsUnlock = true
                continue
            }
            if !entry.isDeleted {
                let unlocked = try await vault.syncSnapshotIfUnlocked()
                guard unlocked?.contains(where: {
                    $0.record.id == id && $0.sealedDigest == entry.sealedDigest
                }) == true else {
                    awaitsUnlock = true
                    continue
                }
            }
            let body = try available[id].map { try PropertyListEncoder().encode(ProtectedVaultSyncRecord($0)) }
            let payload = ClipboardSyncPayload(
                entityKind: .protectedVaultRecord,
                entityIdentifier: id,
                syncVersion: entry.version,
                body: entry.isDeleted ? nil : body
            )
            let encrypted = try await crypto.seal(payload)
            try validate(operation)
            let results = try await transport.push([
                ClipboardSyncUpload(record: encrypted, transportMetadata: entry.transportMetadata)
            ])
            try validate(operation)
            guard results.count == 1, let result = results.first,
                  result.recordName == encrypted.recordName else {
                throw ClipboardCloudSyncError.partialFailure
            }
            journal.entries[id]?.isPending = false
            journal.entries[id]?.transportRevision = result.transportRevision
            journal.entries[id]?.transportMetadata = result.transportMetadata
            try await saveJournal(journal)
        }
        if snapshot == nil {
            guard let digests = try await vault.syncSealedDigests() else {
                return (true, appliedRemote)
            }
            for (id, digest) in digests {
                if journal.entries[id]?.sealedDigest != digest { awaitsUnlock = true }
            }
            let evicted = try await vault.syncEvictedIDs()
            for (id, entry) in journal.entries
            where !entry.isDeleted && entry.isEvicted != true && !evicted.contains(id) && digests[id] == nil {
                awaitsUnlock = true
            }
        }
        return (awaitsUnlock, appliedRemote)
    }

    func suspend() async {
        epoch &+= 1
        suspended = true
        await transport.suspend()
        await crypto.clearCachedKey()
    }

    private func begin() throws -> UInt64 {
        try Task.checkCancellation()
        guard !suspended else { throw CancellationError() }
        return epoch
    }

    func validate(_ operation: UInt64) throws {
        try Task.checkCancellation()
        guard !suspended, operation == epoch else { throw CancellationError() }
    }

    private func loadJournal() async throws -> ProtectedVaultSyncJournal {
        guard let data = try await repository.syncMetadata(
            scope: transport.scope, for: ProtectedVaultSyncJournal.metadataKey
        ) else { return ProtectedVaultSyncJournal() }
        // Evicted entries and tombstones stay, so the journal outgrows the record limit.
        guard data.count <= 8 * 1_024 * 1_024 else { throw ClipboardSyncError.invalidPayload }
        return try PropertyListDecoder().decode(ProtectedVaultSyncJournal.self, from: data)
    }

    func saveJournal(_ value: ProtectedVaultSyncJournal) async throws {
        try await repository.setSyncMetadata(
            PropertyListEncoder().encode(value),
            scope: transport.scope,
            for: ProtectedVaultSyncJournal.metadataKey
        )
    }

    private func reconcile(
        _ snapshot: [ProtectedVaultSyncLocalRecord],
        journal: inout ProtectedVaultSyncJournal,
        operation: UInt64
    ) async throws {
        let current = Dictionary(uniqueKeysWithValues: snapshot.map { ($0.record.id, $0.sealedDigest) })
        for value in snapshot {
            try validate(operation)
            let id = value.record.id
            if let entry = journal.entries[id], !entry.isDeleted,
               entry.sealedDigest == value.sealedDigest { continue }
            let version = ClipboardSyncVersion(
                modifiedAt: Self.transportStableNow(),
                logicalClock: try await repository.reserveSyncLogicalClock(),
                originDeviceIdentifier: localDeviceIdentifier
            )
            let previous = journal.entries[id]
            journal.entries[id] = .init(
                version: version,
                sealedDigest: value.sealedDigest,
                isDeleted: false,
                isPending: true,
                transportRevision: previous?.transportRevision,
                transportMetadata: previous?.transportMetadata
            )
            try await saveJournal(journal)
        }
        let evicted = try await vault.syncEvictedIDs()
        for (id, entry) in Array(journal.entries)
        where !entry.isDeleted && entry.isEvicted != true && current[id] == nil {
            try validate(operation)
            if evicted.contains(id) {
                journal.entries[id]?.isEvicted = true
                journal.entries[id]?.isPending = false
                journal.entries[id]?.sealedDigest = nil
                journal.entries[id]?.transportMetadata = nil
                try await saveJournal(journal)
                continue
            }
            journal.entries[id] = .init(
                version: ClipboardSyncVersion(
                    modifiedAt: Self.transportStableNow(),
                    logicalClock: try await repository.reserveSyncLogicalClock(),
                    originDeviceIdentifier: localDeviceIdentifier
                ),
                sealedDigest: nil,
                isDeleted: true,
                isPending: true,
                transportRevision: entry.transportRevision,
                transportMetadata: entry.transportMetadata
            )
            try await saveJournal(journal)
        }
    }

    static func transportStableNow() -> Date {
        Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down))
    }

}
