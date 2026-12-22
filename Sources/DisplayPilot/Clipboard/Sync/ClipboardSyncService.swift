import CryptoKit
import Foundation

actor ClipboardSyncService: ClipboardDeviceSyncing {
    let repository: any ClipboardRepositoryAccess
    let crypto: any ClipboardSyncCryptographic
    let transport: any ClipboardSyncTransport
    let localDeviceIdentifier: String
    private let includesHistory: @Sendable () async -> Bool
    var devicesByIdentifier: [String: ClipboardSyncDevice] = [:]
    var operationEpoch: UInt64 = 0
    var isSuspended = false

    init(
        repository: any ClipboardRepositoryAccess,
        crypto: any ClipboardSyncCryptographic,
        transport: any ClipboardSyncTransport,
        localDeviceIdentifier: String,
        includesHistory: @escaping @Sendable () async -> Bool = { false }
    ) {
        self.repository = repository
        self.crypto = crypto
        self.transport = transport
        self.localDeviceIdentifier = localDeviceIdentifier
        self.includesHistory = includesHistory
    }

    func prepare() async throws {
        let epoch = try beginOperation()
        let historyEnabled = await includesHistory()
        try validateOperation(epoch)
        try await repository.registerSyncScope(transport.scope, includesHistory: historyEnabled)
        try validateOperation(epoch)
        try await transport.prepare()
        try validateOperation(epoch)
    }

    func pushPendingChanges() async throws {
        let epoch = try beginOperation()
        let historyEnabled = await includesHistory()
        try validateOperation(epoch)
        try await repository.setHistorySyncTrackingEnabled(historyEnabled, scope: transport.scope)
        try validateOperation(epoch)
        let changes = try await repository.pendingSyncChanges(
            scope: transport.scope,
            originDeviceIdentifier: localDeviceIdentifier,
            includesHistory: historyEnabled,
            limit: 200
        )
        try validateOperation(epoch)
        guard !changes.isEmpty else { return }
        var uploads: [ClipboardSyncUpload] = []
        uploads.reserveCapacity(changes.count)
        var changesByRecordName: [String: ClipboardPendingSyncChange] = [:]
        for change in changes {
            try validateOperation(epoch)
            let encrypted = try await crypto.seal(change.payload)
            try validateOperation(epoch)
            let ledger = try await repository.syncLedgerEntry(
                scope: transport.scope,
                recordName: encrypted.recordName
            )
            try validateOperation(epoch)
            uploads.append(ClipboardSyncUpload(
                record: encrypted,
                transportMetadata: ledger?.transportMetadata
            ))
            changesByRecordName[encrypted.recordName] = change
        }

        try validateOperation(epoch)
        let results: [ClipboardSyncPushResult]
        var pushFailure: ClipboardCloudSyncError?
        do {
            results = try await transport.push(uploads)
        } catch let partial as ClipboardSyncPartialPushError {
            results = partial.results
            pushFailure = partial.cause
        }
        try validateOperation(epoch)
        var acknowledgedNames: Set<String> = []
        for result in results {
            try validateOperation(epoch)
            guard let change = changesByRecordName[result.recordName],
                  let upload = uploads.first(where: { $0.record.recordName == result.recordName })
            else { continue }
            let ledger = ClipboardSyncLedgerEntry(
                scope: transport.scope,
                recordName: result.recordName,
                entityKind: change.payload.entityKind,
                entityIdentifier: change.payload.entityIdentifier,
                localEntityIdentifier: change.payload.entityKind == .historyItem
                    ? change.payload.entityIdentifier
                    : nil,
                syncVersion: Self.transportVersion(
                    from: upload.record,
                    originDeviceIdentifier: change.payload.syncVersion.originDeviceIdentifier
                ),
                isDeleted: change.payload.isDeleted,
                transportRevision: result.transportRevision,
                transportMetadata: result.transportMetadata,
                contentDigest: Self.digest(upload.record),
                updatedAt: Date()
            )
            try await repository.acknowledgeSyncChange(ClipboardSyncAcknowledgement(
                queueIdentifiers: change.queueIdentifiers,
                ledgerEntry: ledger
            ))
            try validateOperation(epoch)
            acknowledgedNames.insert(result.recordName)
        }
        if let pushFailure { throw pushFailure }
        guard acknowledgedNames.count == changesByRecordName.count else {
            DisplayPilotLog.clipboard.error(
                "Clipboard sync push incomplete: expected \(changesByRecordName.count, privacy: .public), acknowledged \(acknowledgedNames.count, privacy: .public)"
            )
            throw ClipboardCloudSyncError.partialFailure
        }
    }

    func pullRemoteChanges() async throws {
        let epoch = try beginOperation()
        let batch = try await transport.pull()
        try validateOperation(epoch)
        var unreadable = ClipboardUnreadableRecords()
        for value in batch.records {
            try validateOperation(epoch)
            let payload: ClipboardSyncPayload
            do {
                payload = try await crypto.open(value.record)
            } catch {
                try unreadable.skip(value.record, after: error, decrypted: false)
                continue
            }
            unreadable.noteDecrypted()
            try validateOperation(epoch)
            do {
                try await apply(payload, from: value, operationEpoch: epoch)
            } catch {
                try unreadable.skip(value.record, after: error, decrypted: true)
            }
        }
        try unreadable.finish()
        for recordName in batch.externallyDeletedRecordNames {
            try validateOperation(epoch)
            try await repository.markSyncRecordExternallyDeleted(
                scope: transport.scope,
                recordName: recordName
            )
            try validateOperation(epoch)
        }
        try validateOperation(epoch)
        try await transport.acknowledgePull()
        try validateOperation(epoch)
    }

    private func apply(
        _ payload: ClipboardSyncPayload,
        from value: ClipboardSyncPulledRecord,
        operationEpoch epoch: UInt64
    ) async throws {
        switch payload.entityKind {
        case .collection, .smartCollection, .snippet, .historyItem:
            _ = try await repository.applyRemoteSyncPayload(
                payload,
                scope: transport.scope,
                recordName: value.record.recordName,
                transportRevision: value.transportRevision,
                transportMetadata: value.transportMetadata,
                contentDigest: Self.digest(value.record),
                localDeviceIdentifier: localDeviceIdentifier
            )
            try validateOperation(epoch)
        case .device:
            try await receiveDevice(payload, transportRecord: value, operationEpoch: epoch)
        case .handoff:
            try await receiveHandoff(payload, transportRecord: value, operationEpoch: epoch)
        case .protectedVaultRecord:
            throw ClipboardSyncError.invalidPayload
        }
    }

    func suspend() async {
        operationEpoch &+= 1
        isSuspended = true
        await transport.suspend()
        await crypto.clearCachedKey()
    }

    func beginOperation() throws -> UInt64 {
        try Task.checkCancellation()
        guard !isSuspended else { throw CancellationError() }
        return operationEpoch
    }

    func validateOperation(_ epoch: UInt64) throws {
        try Task.checkCancellation()
        guard !isSuspended, epoch == operationEpoch else { throw CancellationError() }
    }

    static func digest(_ record: ClipboardEncryptedSyncRecord) -> Data {
        var data = Data(record.recordName.utf8)
        data.append(record.encryptedPayload)
        return Data(SHA256.hash(data: data))
    }

    static func transportVersion(
        from record: ClipboardEncryptedSyncRecord,
        originDeviceIdentifier: String
    ) -> ClipboardSyncVersion {
        ClipboardSyncVersion(
            modifiedAt: record.modifiedAt,
            logicalClock: record.logicalClock,
            originDeviceIdentifier: originDeviceIdentifier
        )
    }
}
