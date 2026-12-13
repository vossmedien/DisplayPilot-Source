import CloudKit
import Foundation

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

    init(zoneID: CKRecordZone.ID, assetDirectory: URL, stateWriter: @escaping StateWriter) {
        self.zoneID = zoneID
        self.assetDirectory = assetDirectory
        self.stateWriter = stateWriter
    }

    func stage(_ values: [ClipboardCloudUpload]) {
        for value in values { uploads[value.record.recordName] = value }
    }

    func drainPushResults() -> [ClipboardCloudPushResult] {
        defer { pushResults.removeAll(keepingCapacity: true) }
        return pushResults
    }

    func drainPullBatch() -> ClipboardCloudPullBatch {
        defer {
            pulledRecords.removeAll(keepingCapacity: true)
            deletedRecordNames.removeAll(keepingCapacity: true)
        }
        return ClipboardCloudPullBatch(
            records: pulledRecords,
            externallyDeletedRecordNames: deletedRecordNames
        )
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

    func persistAcknowledgedState() async throws {
        guard let pendingStateSerialization else { return }
        try await stateWriter(pendingStateSerialization)
        self.pendingStateSerialization = nil
    }

    func handleEvent(_ event: CKSyncEngine.Event, syncEngine: CKSyncEngine) async {
        switch event {
        case .stateUpdate(let update):
            do {
                pendingStateSerialization = try PropertyListEncoder().encode(update.stateSerialization)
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
        let pending = syncEngine.state.pendingRecordZoneChanges.filter(context.options.scope.contains)
        var records: [CKRecord] = []
        var deletions: [CKRecord.ID] = []
        for change in pending {
            switch change {
            case .saveRecord(let recordID):
                guard recordID.zoneID == zoneID, let upload = uploads[recordID.recordName] else { continue }
                do {
                    let encoded = try codec.encode(upload, zoneID: zoneID, assetDirectory: assetDirectory)
                    records.append(encoded.record)
                    temporaryAssets[recordID.recordName] = encoded.temporaryAssetURL
                } catch {
                    operationErrors.append(ClipboardCloudErrorClassifier.classify(error))
                }
            case .deleteRecord(let recordID):
                if recordID.zoneID == zoneID { deletions.append(recordID) }
            @unknown default:
                continue
            }
        }
        guard !records.isEmpty || !deletions.isEmpty else { return nil }
        return CKSyncEngine.RecordZoneChangeBatch(
            recordsToSave: records,
            recordIDsToDelete: deletions,
            atomicByZone: false
        )
    }

    private func receiveFetchedChanges(_ changes: CKSyncEngine.Event.FetchedRecordZoneChanges) {
        for modification in changes.modifications {
            let record = modification.record
            guard record.recordID.zoneID == zoneID,
                  record.recordType == CloudKitClipboardRecordCodec.recordType else { continue }
            do {
                pulledRecords.append(try codec.decode(record))
            } catch {
                operationErrors.append(ClipboardCloudErrorClassifier.classify(error))
            }
        }
        deletedRecordNames += changes.deletions.compactMap { deletion in
            deletion.recordID.zoneID == zoneID ? deletion.recordID.recordName : nil
        }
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

    static func conflictingServerRecord(from error: Error, matching recordID: CKRecord.ID) -> CKRecord? {
        let source = error as NSError
        guard source.domain == CKErrorDomain,
              source.code == CKError.serverRecordChanged.rawValue,
              let record = source.userInfo[CKRecordChangedErrorServerRecordKey] as? CKRecord,
              record.recordID == recordID,
              record.recordType == CloudKitClipboardRecordCodec.recordType else { return nil }
        return record
    }

    private func cleanupAsset(recordName: String) {
        guard let url = temporaryAssets.removeValue(forKey: recordName) else { return }
        try? FileManager.default.removeItem(at: url)
    }
}
