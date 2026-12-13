import Foundation

protocol ClipboardSyncCryptographic: AnyObject, Sendable {
    func seal(_ payload: ClipboardSyncPayload) async throws -> ClipboardEncryptedSyncRecord
    func open(_ record: ClipboardEncryptedSyncRecord) async throws -> ClipboardSyncPayload
    func recordName(entityKind: ClipboardSyncEntityKind, entityIdentifier: String) async throws -> String
    func deviceTag(for deviceIdentifier: String) async throws -> String
    func keyFingerprint() async throws -> String
    func recoveryCode() async throws -> String
    func importRecoveryCode(_ value: String) async throws
    func clearCachedKey() async
    func eraseSyncKey() async throws
}

protocol ClipboardSyncTransport: Sendable {
    var scope: ClipboardSyncScope { get }
    func prepare() async throws
    func push(_ uploads: [ClipboardSyncUpload]) async throws -> [ClipboardSyncPushResult]
    func pull() async throws -> ClipboardSyncPullBatch
    func acknowledgePull() async throws
    func suspend() async
}

extension ClipboardSyncTransport {
    var scope: ClipboardSyncScope { .iCloudPrivate }
    func acknowledgePull() async throws {}
}

typealias ClipboardCloudSyncing = ClipboardSyncTransport

protocol ClipboardSyncRepository: Sendable {
    func pendingSyncChanges(
        scope: ClipboardSyncScope,
        originDeviceIdentifier: String,
        includesHistory: Bool,
        limit: Int
    ) async throws -> [ClipboardPendingSyncChange]
    func acknowledgeSyncChange(_ acknowledgement: ClipboardSyncAcknowledgement) async throws
    func applyRemoteSyncPayload(
        _ payload: ClipboardSyncPayload,
        scope: ClipboardSyncScope,
        recordName: String,
        transportRevision: String?,
        transportMetadata: Data?,
        contentDigest: Data?,
        localDeviceIdentifier: String
    ) async throws -> ClipboardRemoteApplyOutcome
    func syncLedgerEntry(scope: ClipboardSyncScope, recordName: String) async throws -> ClipboardSyncLedgerEntry?
    func syncMetadata(scope: ClipboardSyncScope, for key: String) async throws -> Data?
    func setSyncMetadata(_ value: Data?, scope: ClipboardSyncScope, for key: String) async throws
    func registerSyncScope(_ scope: ClipboardSyncScope, includesHistory: Bool) async throws
    func removeSyncScope(_ scope: ClipboardSyncScope) async throws
    func reserveSyncLogicalClock() async throws -> Int64
    func setHistorySyncTrackingEnabled(_ enabled: Bool) async throws
    func setHistorySyncTrackingEnabled(_ enabled: Bool, scope: ClipboardSyncScope) async throws
    func markSyncRecordExternallyDeleted(scope: ClipboardSyncScope, recordName: String) async throws
    func purgeSyncTombstones(scope: ClipboardSyncScope, olderThan date: Date) async throws -> Int
}
