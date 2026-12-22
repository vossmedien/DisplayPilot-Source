import CloudKit
import Foundation

actor CloudKitClipboardSyncService: ClipboardCloudSyncing {
    typealias StateReader = @Sendable () async throws -> Data?
    typealias StateWriter = @Sendable (Data) async throws -> Void

    static let defaultContainerIdentifier = DistributionProfile.current.cloudKitContainerIdentifier
    static let zoneName = "DisplayPilotClipboardZone"
    static let protectedVaultZoneName = "DisplayPilotProtectedVaultZone"

    static let defaultAssetDirectory = FileManager.default.temporaryDirectory
        .appendingPathComponent("DisplayPilot-Clipboard-CloudKit", isDirectory: true)

    private static let launchAssetPurge: Void = {
        // Listed before this run writes its first asset, so only leftovers are named.
        let leftovers = storedAssets(in: defaultAssetDirectory)
        guard !leftovers.isEmpty else { return }
        Task.detached(priority: .utility) {
            for file in leftovers { try? FileManager.default.removeItem(at: file) }
        }
    }()

    /// Removes upload assets a previous run left behind. Runs once per process.
    static func purgeLeftoverAssetsOnce() { _ = launchAssetPurge }

    static func storedAssets(in directory: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "asset" }
    }

    private let container: CKContainer
    private let database: CKDatabase
    private let zoneID: CKRecordZone.ID
    private let assetDirectory: URL
    private let stateReader: StateReader
    private let stateWriter: StateWriter
    private var delegate: CloudKitClipboardSyncDelegate?
    private var engine: CKSyncEngine?
    private var operationEpoch: UInt64 = 0
    private var isSuspended = false

    nonisolated let scope: ClipboardSyncScope

    init(
        containerIdentifier: String = defaultContainerIdentifier,
        zoneName: String = zoneName,
        scope: ClipboardSyncScope = .iCloudPrivate,
        assetDirectory: URL = defaultAssetDirectory,
        stateReader: @escaping StateReader = { nil },
        stateWriter: @escaping StateWriter = { _ in }
    ) {
        let container = CKContainer(identifier: containerIdentifier)
        self.container = container
        self.database = container.privateCloudDatabase
        self.zoneID = CKRecordZone.ID(zoneName: zoneName, ownerName: CKCurrentUserDefaultName)
        self.scope = scope
        self.assetDirectory = assetDirectory
        self.stateReader = stateReader
        self.stateWriter = stateWriter
    }

    func prepare() async throws {
        let epoch = try beginOperation()
        try await prepare(operationEpoch: epoch)
    }

    private func prepare(operationEpoch: UInt64) async throws {
        try validateOperation(operationEpoch)
        guard engine == nil else { return }
        do {
            guard try await container.accountStatus() == .available else {
                throw ClipboardCloudSyncError.accountUnavailable
            }
            try validateOperation(operationEpoch)
            let serialization = try await loadStateSerialization(operationEpoch: operationEpoch)
            try validateOperation(operationEpoch)
            let delegate = CloudKitClipboardSyncDelegate(
                zoneID: zoneID,
                assetDirectory: assetDirectory,
                stateWriter: stateWriter
            )
            var configuration = CKSyncEngine.Configuration(
                database: database,
                stateSerialization: serialization,
                delegate: delegate
            )
            configuration.automaticallySync = false
            let engine = CKSyncEngine(configuration)
            self.delegate = delegate
            self.engine = engine
            if serialization == nil {
                try validateOperation(operationEpoch)
                engine.state.add(pendingDatabaseChanges: [.saveZone(CKRecordZone(zoneID: zoneID))])
                try await engine.sendChanges()
                try validateOperation(operationEpoch)
                try await throwFirstDelegateError(operationEpoch: operationEpoch)
                try await delegate.persistAcknowledgedState()
                try validateOperation(operationEpoch)
            }
        } catch let error as ClipboardCloudSyncError {
            await resetAfterFailure()
            throw error
        } catch {
            await resetAfterFailure()
            throw ClipboardCloudErrorClassifier.classify(error)
        }
    }

    func push(_ uploads: [ClipboardCloudUpload]) async throws -> [ClipboardCloudPushResult] {
        let operationEpoch = try beginOperation()
        guard !uploads.isEmpty else { return [] }
        try await prepare(operationEpoch: operationEpoch)
        try validateOperation(operationEpoch)
        guard let engine, let delegate else { throw ClipboardCloudSyncError.zoneUnavailable }
        await delegate.beginOperation()
        await delegate.stage(uploads)
        try validateOperation(operationEpoch)
        let recordIDs = uploads.map {
            CKRecord.ID(recordName: $0.record.recordName, zoneID: zoneID)
        }
        engine.state.add(pendingRecordZoneChanges: recordIDs.map(CKSyncEngine.PendingRecordZoneChange.saveRecord))
        var sendFailure: ClipboardCloudSyncError?
        do {
            try await engine.sendChanges(.init(scope: .recordIDs(recordIDs)))
        } catch {
            sendFailure = ClipboardCloudErrorClassifier.classify(error)
        }
        try validateOperation(operationEpoch)
        // Per-record errors are more specific than the engine's aggregate error,
        // and only a conflict leads to the store's retry.
        let recordErrors = await delegate.drainErrors()
        let failure: ClipboardCloudSyncError? = recordErrors.contains(.serverRecordChanged)
            ? .serverRecordChanged
            : recordErrors.first ?? sendFailure
        let results = await delegate.drainPushResults()
        try validateOperation(operationEpoch)
        if let failure {
            DisplayPilotLog.clipboard.error("CloudKit operation failed: \(String(describing: failure), privacy: .public)")
            guard !results.isEmpty else { throw failure }
            throw ClipboardSyncPartialPushError(results: results, cause: failure)
        }
        do {
            try await delegate.persistAcknowledgedState()
        } catch {
            throw ClipboardCloudErrorClassifier.classify(error)
        }
        try validateOperation(operationEpoch)
        return results
    }

    func pull() async throws -> ClipboardCloudPullBatch {
        let operationEpoch = try beginOperation()
        try await prepare(operationEpoch: operationEpoch)
        try validateOperation(operationEpoch)
        guard let engine, let delegate else { throw ClipboardCloudSyncError.zoneUnavailable }
        await delegate.beginOperation()
        do {
            try await engine.fetchChanges(.init(scope: .zoneIDs([zoneID])))
            try validateOperation(operationEpoch)
            try await throwFirstDelegateError(operationEpoch: operationEpoch)
            // Also covers a loss during an earlier push.
            guard await !delegate.lostFetchedRecords else { throw ClipboardCloudSyncError.partialFailure }
            try validateOperation(operationEpoch)
            let batch = await delegate.pendingPullBatch()
            try validateOperation(operationEpoch)
            return batch
        } catch let error as ClipboardCloudSyncError {
            // A new engine refetches from the last saved state.
            if await delegate.lostFetchedRecords { await resetAfterFailure() }
            throw error
        } catch {
            throw ClipboardCloudErrorClassifier.classify(error)
        }
    }

    func suspend() async {
        operationEpoch &+= 1
        isSuspended = true
        if let engine { await engine.cancelOperations() }
        await delegate?.clearStagedData()
        engine = nil
        delegate = nil
    }

    func acknowledgePull() async throws {
        let epoch = try beginOperation()
        try await delegate?.acknowledgePull()
        try validateOperation(epoch)
    }

    private func loadStateSerialization(
        operationEpoch: UInt64
    ) async throws -> CKSyncEngine.State.Serialization? {
        let storedData = try await stateReader()
        try validateOperation(operationEpoch)
        guard let data = storedData else { return nil }
        do {
            return try PropertyListDecoder().decode(CKSyncEngine.State.Serialization.self, from: data)
        } catch {
            return nil
        }
    }

    private func throwFirstDelegateError(operationEpoch: UInt64) async throws {
        let first = await delegate?.drainErrors().first
        try validateOperation(operationEpoch)
        guard let first else { return }
        DisplayPilotLog.clipboard.error("CloudKit operation failed: \(String(describing: first), privacy: .public)")
        throw first
    }

    private func beginOperation() throws -> UInt64 {
        try Task.checkCancellation()
        guard !isSuspended else { throw CancellationError() }
        return operationEpoch
    }

    private func validateOperation(_ epoch: UInt64) throws {
        try Task.checkCancellation()
        guard !isSuspended, epoch == operationEpoch else { throw CancellationError() }
    }

    private func resetAfterFailure() async {
        await delegate?.clearStagedData()
        engine = nil
        delegate = nil
    }
}
