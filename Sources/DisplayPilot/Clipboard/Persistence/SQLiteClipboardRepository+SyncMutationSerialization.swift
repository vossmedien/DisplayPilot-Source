import Foundation

extension SQLiteClipboardRepository {
    func acknowledgeSyncChange(_ acknowledgement: ClipboardSyncAcknowledgement) async throws {
        try await withSerializedMutation {
            try acknowledgeSyncChangeSerialized(acknowledgement)
        }
    }

    func purgeSyncTombstones(scope: ClipboardSyncScope, olderThan date: Date) async throws -> Int {
        try await withSerializedMutation {
            try purgeSyncTombstonesSerialized(scope: scope, olderThan: date)
        }
    }

    func setSyncMetadata(_ value: Data?, scope: ClipboardSyncScope, for key: String) async throws {
        try await withSerializedMutation {
            try setSyncMetadataSerialized(value, scope: scope, for: key)
        }
    }

    func markSyncRecordExternallyDeleted(scope: ClipboardSyncScope, recordName: String) async throws {
        try await withSerializedMutation {
            try markSyncRecordExternallyDeletedSerialized(scope: scope, recordName: recordName)
        }
    }

    func reserveSyncLogicalClock() async throws -> Int64 {
        try await withSerializedMutation {
            try reserveSyncLogicalClockSerialized()
        }
    }

    func registerSyncScope(_ scope: ClipboardSyncScope, includesHistory: Bool) async throws {
        try await withSerializedMutation {
            try registerSyncScopeSerialized(scope, includesHistory: includesHistory)
        }
    }

    func removeSyncScope(_ scope: ClipboardSyncScope) async throws {
        try await withSerializedMutation {
            try removeSyncScopeSerialized(scope)
        }
    }

    func setHistorySyncTrackingEnabled(_ enabled: Bool) async throws {
        try await withSerializedMutation {
            try setHistorySyncTrackingEnabledSerialized(enabled)
        }
    }

    func setHistorySyncTrackingEnabled(_ enabled: Bool, scope: ClipboardSyncScope) async throws {
        try await withSerializedMutation {
            try setHistorySyncTrackingEnabledSerialized(enabled, scope: scope)
        }
    }
}
