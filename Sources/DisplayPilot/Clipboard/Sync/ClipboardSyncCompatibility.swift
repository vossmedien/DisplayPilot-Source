import Foundation

extension ClipboardSyncLedgerEntry {
    init(
        recordName: String,
        entityKind: ClipboardSyncEntityKind,
        entityIdentifier: String,
        localEntityIdentifier: String? = nil,
        syncVersion: ClipboardSyncVersion,
        isDeleted: Bool,
        cloudChangeTag: String?,
        cloudSystemFields: Data? = nil,
        contentDigest: Data?,
        updatedAt: Date
    ) {
        self.init(
            scope: .iCloudPrivate,
            recordName: recordName,
            entityKind: entityKind,
            entityIdentifier: entityIdentifier,
            localEntityIdentifier: localEntityIdentifier,
            syncVersion: syncVersion,
            isDeleted: isDeleted,
            transportRevision: cloudChangeTag,
            transportMetadata: cloudSystemFields,
            contentDigest: contentDigest,
            updatedAt: updatedAt
        )
    }

    var cloudChangeTag: String? {
        get { transportRevision }
        set { transportRevision = newValue }
    }

    var cloudSystemFields: Data? {
        get { transportMetadata }
        set { transportMetadata = newValue }
    }
}

extension ClipboardSyncUpload {
    init(record: ClipboardEncryptedSyncRecord, cloudSystemFields: Data?) {
        self.init(record: record, transportMetadata: cloudSystemFields)
    }
    var cloudSystemFields: Data? { transportMetadata }
}

extension ClipboardSyncPushResult {
    init(recordName: String, cloudChangeTag: String?, cloudSystemFields: Data) {
        self.init(
            recordName: recordName,
            transportRevision: cloudChangeTag,
            transportMetadata: cloudSystemFields
        )
    }
    var cloudChangeTag: String? { transportRevision }
    var cloudSystemFields: Data { transportMetadata }
}

extension ClipboardSyncPulledRecord {
    init(record: ClipboardEncryptedSyncRecord, cloudChangeTag: String?, cloudSystemFields: Data) {
        self.init(
            record: record,
            transportRevision: cloudChangeTag,
            transportMetadata: cloudSystemFields
        )
    }
    var cloudChangeTag: String? { transportRevision }
    var cloudSystemFields: Data { transportMetadata }
}

extension ClipboardSyncService {
    init(
        repository: any ClipboardRepositoryAccess,
        crypto: any ClipboardSyncCryptographic,
        cloud: any ClipboardCloudSyncing,
        localDeviceIdentifier: String,
        includesHistory: @escaping @Sendable () async -> Bool = { false }
    ) {
        self.init(
            repository: repository,
            crypto: crypto,
            transport: cloud,
            localDeviceIdentifier: localDeviceIdentifier,
            includesHistory: includesHistory
        )
    }
}

extension ClipboardSyncRepository {
    func pendingSyncChanges(
        originDeviceIdentifier: String,
        includesHistory: Bool,
        limit: Int
    ) async throws -> [ClipboardPendingSyncChange] {
        try await pendingSyncChanges(
            scope: .iCloudPrivate,
            originDeviceIdentifier: originDeviceIdentifier,
            includesHistory: includesHistory,
            limit: limit
        )
    }

    func syncLedgerEntry(recordName: String) async throws -> ClipboardSyncLedgerEntry? {
        try await syncLedgerEntry(scope: .iCloudPrivate, recordName: recordName)
    }

    func applyRemoteSyncPayload(
        _ payload: ClipboardSyncPayload,
        recordName: String,
        cloudChangeTag: String?,
        cloudSystemFields: Data?,
        contentDigest: Data?,
        localDeviceIdentifier: String
    ) async throws -> ClipboardRemoteApplyOutcome {
        try await applyRemoteSyncPayload(
            payload,
            scope: .iCloudPrivate,
            recordName: recordName,
            transportRevision: cloudChangeTag,
            transportMetadata: cloudSystemFields,
            contentDigest: contentDigest,
            localDeviceIdentifier: localDeviceIdentifier
        )
    }

    func syncMetadata(for key: String) async throws -> Data? {
        try await syncMetadata(scope: .iCloudPrivate, for: key)
    }

    func setSyncMetadata(_ value: Data?, for key: String) async throws {
        try await setSyncMetadata(value, scope: .iCloudPrivate, for: key)
    }

    func markSyncRecordExternallyDeleted(recordName: String) async throws {
        try await markSyncRecordExternallyDeleted(scope: .iCloudPrivate, recordName: recordName)
    }

    func purgeSyncTombstones(olderThan date: Date) async throws -> Int {
        try await purgeSyncTombstones(scope: .iCloudPrivate, olderThan: date)
    }
}
