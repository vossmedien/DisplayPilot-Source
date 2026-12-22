import CloudKit
import Foundation
import OSLog

actor CloudKitClipboardSyncDelegate: CKSyncEngineDelegate {
    typealias StateWriter = @Sendable (Data) async throws -> Void

    private let zoneID: CKRecordZone.ID
    private let assetDirectory: URL
    private let stateWriter: StateWriter
    private let codec = CloudKitClipboardRecordCodec()
    private var uploads: [String: ClipboardCloudUpload] = [:]
    private var temporaryAssets: [String: URL] = [:]
    private var pushResults: [ClipboardCloudPushResult] = []
    private var pulledRecords: [ClipboardCloudPulledRecord] = []
    private var deletedRecordNames: [String] = []
    private var operationErrors: [ClipboardCloudSyncError] = []
    private var pendingStateSerialization: Data?
    private var deliveredRecordCount = 0
    private var deliveredDeletionCount = 0
    private(set) var lostFetchedRecords = false

    init(zoneID: CKRecordZone.ID, assetDirectory: URL, stateWriter: @escaping StateWriter) {
        self.zoneID = zoneID
        self.assetDirectory = assetDirectory
        self.stateWriter = stateWriter
    }

    /// Starts a push or pull: errors and results left over from an earlier
    /// operation must not fail or acknowledge this one. Pulled records stay.
    func beginOperation() {
        operationErrors.removeAll(keepingCapacity: true)
        pushResults.removeAll(keepingCapacity: true)
    }

    func stage(_ values: [ClipboardCloudUpload]) {
        for value in values { uploads[value.record.recordName] = value }
    }

    func drainPushResults() -> [ClipboardCloudPushResult] {
        defer { pushResults.removeAll(keepingCapacity: true) }
        return pushResults
    }

    func bufferPulled(records: [ClipboardCloudPulledRecord], deletedRecordNames names: [String]) {
        pulledRecords += records
        deletedRecordNames += names
    }

    /// Keeps the records until `acknowledgePull`, so a failed application sees them again.
    func pendingPullBatch() -> ClipboardCloudPullBatch {
        deliveredRecordCount = pulledRecords.count
        deliveredDeletionCount = deletedRecordNames.count
        return ClipboardCloudPullBatch(
            records: pulledRecords,
            externallyDeletedRecordNames: deletedRecordNames
        )
    }

    func acknowledgePull() async throws {
        pulledRecords.removeFirst(min(deliveredRecordCount, pulledRecords.count))
        deletedRecordNames.removeFirst(min(deliveredDeletionCount, deletedRecordNames.count))
        deliveredRecordCount = 0
        deliveredDeletionCount = 0
        try await persistAcknowledgedState()
    }

    func drainErrors() -> [ClipboardCloudSyncError] {
        defer { operationErrors.removeAll(keepingCapacity: true) }
        return operationErrors
    }

    func clearStagedData() {
        uploads.removeAll(keepingCapacity: false)
        for url in temporaryAssets.values { try? FileManager.default.removeItem(at: url) }
        temporaryAssets.removeAll(keepingCapacity: false)
        pendingStateSerialization = nil
    }

    func stageStateSerialization(_ data: Data) {
        pendingStateSerialization = data
    }

    /// The engine state covers fetched changes. Persisting it while those are not
    /// applied yet would lose them after a restart.
    func persistAcknowledgedState() async throws {
        guard !lostFetchedRecords, pulledRecords.isEmpty, deletedRecordNames.isEmpty,
              let pendingStateSerialization else { return }
        try await stateWriter(pendingStateSerialization)
        self.pendingStateSerialization = nil
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            do {
                stageStateSerialization(try PropertyListEncoder().encode(update.stateSerialization))
            } catch {
                operationErrors.append(ClipboardCloudErrorClassifier.classify(error))
            }
        case .fetchedRecordZoneChanges(let changes):
            receiveFetchedChanges(changes)
        case .sentRecordZoneChanges(let changes):
            receiveSentChanges(changes)
        case .sentDatabaseChanges(let changes):
            for failure in changes.failedZoneSaves where failure.zone.zoneID == zoneID {
                operationErrors.append(ClipboardCloudErrorClassifier.classify(failure.error))
            }
        case .accountChange, .fetchedDatabaseChanges, .willFetchChanges,
             .willFetchRecordZoneChanges, .didFetchRecordZoneChanges,
             .didFetchChanges, .willSendChanges, .didSendChanges:
            break
        @unknown default:
            break
        }
    }

    func nextRecordZoneChangeBatch(
        _ context: CKSyncEngine.SendChangesContext,
        syncEngine: CKSyncEngine
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        await recordZoneChangeBatch(
            for: syncEngine.state.pendingRecordZoneChanges.filter(context.options.scope.contains)
        )
    }

    /// CloudKit fills the batch only up to its request limit and asks again for the rest,
    /// so records (and their temporary assets) are encoded on demand.
    func recordZoneChangeBatch(
        for changes: [CKSyncEngine.PendingRecordZoneChange]
    ) async -> CKSyncEngine.RecordZoneChangeBatch? {
        let sendable = changes.filter { change in
            switch change {
            case .saveRecord(let recordID):
                recordID.zoneID == zoneID && uploads[recordID.recordName] != nil
            case .deleteRecord(let recordID):
                recordID.zoneID == zoneID
            @unknown default:
                false
            }
        }
        guard !sendable.isEmpty else { return nil }
        var batch = await CKSyncEngine.RecordZoneChangeBatch(pendingChanges: sendable) { recordID in
            await self.encodedRecord(for: recordID)
        }
        batch?.atomicByZone = false
        return batch
    }

    private func encodedRecord(for recordID: CKRecord.ID) -> CKRecord? {
        guard let upload = uploads[recordID.recordName] else { return nil }
        do {
            let encoded = try codec.encode(upload, zoneID: zoneID, assetDirectory: assetDirectory)
            cleanupAsset(recordName: recordID.recordName)
            temporaryAssets[recordID.recordName] = encoded.temporaryAssetURL
            return encoded.record
        } catch {
            operationErrors.append(ClipboardCloudErrorClassifier.classify(error))
            // The engine keeps the change pending; without this it would ask forever.
            uploads.removeValue(forKey: recordID.recordName)
            return nil
        }
    }

    private func receiveFetchedChanges(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) {
        bufferFetched(
            changes.modifications.map(\.record),
            deletedRecordNames: changes.deletions.compactMap { deletion in
                deletion.recordID.zoneID == zoneID ? deletion.recordID.recordName : nil
            }
        )
    }

    func bufferFetched(_ fetched: [CKRecord], deletedRecordNames names: [String]) {
        var records: [ClipboardCloudPulledRecord] = []
        var unreadableCount = 0
        for record in fetched {
            guard record.recordID.zoneID == zoneID,
                  record.recordType == CloudKitClipboardRecordCodec.recordType else { continue }
            do {
                records.append(try codec.decode(record))
            } catch ClipboardCloudSyncError.invalidRecord {
                // Can never be read; failing the pull would block sync for good.
                unreadableCount += 1
            } catch {
                // A local read failure. The engine will not deliver this again,
                // so its state must not be saved.
                lostFetchedRecords = true
                operationErrors.append(ClipboardCloudErrorClassifier.classify(error))
            }
        }
        Self.reportUndecodable(count: unreadableCount)
        bufferPulled(records: records, deletedRecordNames: names)
    }

    private func receiveSentChanges(_ changes: CKSyncEngine.Event.SentRecordZoneChanges) {
        let failures = changes.failedRecordSaves.filter { $0.record.recordID.zoneID == zoneID }
        let failureCounts = Dictionary(grouping: failures, by: { ($0.error as NSError).code })
        for (code, values) in failureCounts {
            DisplayPilotLog.clipboard.error(
                "CloudKit record save failed: code \(code, privacy: .public), count \(values.count, privacy: .public)"
            )
        }
        for record in changes.savedRecords where record.recordID.zoneID == zoneID {
            do {
                pushResults.append(try codec.pushResult(from: record))
            } catch {
                operationErrors.append(ClipboardCloudErrorClassifier.classify(error))
            }
            cleanupAsset(recordName: record.recordID.recordName)
            uploads.removeValue(forKey: record.recordID.recordName)
        }
        for failure in failures {
            if ClipboardCloudErrorClassifier.classify(failure.error) == .serverRecordChanged {
                guard let serverRecord = Self.conflictingServerRecord(
                    from: failure.error,
                    matching: failure.record.recordID
                ) else {
                    operationErrors.append(.invalidRecord)
                    cleanupAsset(recordName: failure.record.recordID.recordName)
                    continue
                }
                do {
                    pulledRecords.append(try codec.decode(serverRecord))
                    operationErrors.append(.serverRecordChanged)
                } catch {
                    operationErrors.append(.invalidRecord)
                }
            } else {
                operationErrors.append(ClipboardCloudErrorClassifier.classify(failure.error))
            }
            cleanupAsset(recordName: failure.record.recordID.recordName)
        }
    }

    private func cleanupAsset(recordName: String) {
        guard let url = temporaryAssets.removeValue(forKey: recordName) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
