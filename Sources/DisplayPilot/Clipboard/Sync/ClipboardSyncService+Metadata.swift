import Foundation

extension ClipboardSyncService {
    func shouldApplyMetadata(
        _ payload: ClipboardSyncPayload,
        recordName: String,
        operationEpoch: UInt64
    ) async throws -> Bool {
        try validateOperation(operationEpoch)
        guard let existing = try await repository.syncLedgerEntry(
            scope: transport.scope,
            recordName: recordName
        ) else {
            try validateOperation(operationEpoch)
            return true
        }
        try validateOperation(operationEpoch)
        return payload.syncVersion.isNewer(than: existing.syncVersion)
    }

    func recordMetadata(
        _ payload: ClipboardSyncPayload,
        transportRecord: ClipboardSyncPulledRecord,
        localEntityIdentifier: String?,
        operationEpoch: UInt64
    ) async throws {
        try validateOperation(operationEpoch)
        let ledger = ClipboardSyncLedgerEntry(
            scope: transport.scope,
            recordName: transportRecord.record.recordName,
            entityKind: payload.entityKind,
            entityIdentifier: payload.entityIdentifier,
            localEntityIdentifier: localEntityIdentifier,
            syncVersion: payload.syncVersion,
            isDeleted: payload.isDeleted,
            transportRevision: transportRecord.transportRevision,
            transportMetadata: transportRecord.transportMetadata,
            contentDigest: ClipboardSyncService.digest(transportRecord.record),
            updatedAt: Date()
        )
        try await repository.acknowledgeSyncChange(ClipboardSyncAcknowledgement(
            queueIdentifiers: [],
            ledgerEntry: ledger
        ))
        try validateOperation(operationEpoch)
    }

    func encode<Value: Encodable>(_ value: Value) throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(value)
    }

    func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value {
        do { return try PropertyListDecoder().decode(type, from: data) }
        catch { throw ClipboardSyncError.invalidPayload }
    }

    func normalizedDeviceAlias(_ value: String) -> String {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "Mac" : String(trimmed.prefix(80))
    }
}
