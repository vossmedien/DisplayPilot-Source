import Foundation
import OSLog

actor DisplayPilotDeviceSyncTransport: ClipboardSyncTransport {
    typealias CursorReader = @Sendable () async throws -> Data?
    typealias CursorWriter = @Sendable (Data) async throws -> Void

    private let api: DeviceSyncRelayAPIClient
    private let state: DeviceSyncLocalState
    private let identity: DeviceSyncIdentity
    private let channel: DeviceSyncRecordChannel
    private let transportScope: ClipboardSyncScope
    private let cursorReader: CursorReader
    private let cursorWriter: CursorWriter
    private var cursor: Int64?
    private var pendingCursor: Int64?
    private var operationEpoch: UInt64 = 0
    private var isSuspended = false

    nonisolated var scope: ClipboardSyncScope { transportScope }

    init(
        api: DeviceSyncRelayAPIClient,
        state: DeviceSyncLocalState,
        identity: DeviceSyncIdentity,
        channel: DeviceSyncRecordChannel = .library,
        scope: ClipboardSyncScope? = nil,
        cursorReader: @escaping CursorReader = { nil },
        cursorWriter: @escaping CursorWriter = { _ in }
    ) {
        self.api = api
        self.state = state
        self.identity = identity
        self.channel = channel
        self.transportScope = scope ?? (channel == .protectedVault
            ? .displayPilotVault(groupIdentifier: state.groupIdentifier)
            : state.scope)
        self.cursorReader = cursorReader
        self.cursorWriter = cursorWriter
    }

    func prepare() async throws {
        let operationEpoch = try beginOperation()
        try await prepare(operationEpoch: operationEpoch)
    }

    private func prepare(operationEpoch: UInt64) async throws {
        try validateOperation(operationEpoch)
        if cursor == nil {
            let restored = try await cursorReader().flatMap(Self.decodeCursor) ?? 0
            try validateOperation(operationEpoch)
            cursor = restored
        }
        try validateOperation(operationEpoch)
        let _: DeviceSyncEnvelopeResponse = try await api.send(
            path: "v1/sync/keys/current",
            body: DeviceSyncEmptyResponse(ok: true),
            authorization: .device(state: state, signingPrivateKey: identity.signingPrivateKey)
        )
        try validateOperation(operationEpoch)
    }

    func push(_ uploads: [ClipboardSyncUpload]) async throws -> [ClipboardSyncPushResult] {
        let operationEpoch = try beginOperation()
        guard !uploads.isEmpty else { return [] }
        guard uploads.allSatisfy({ channel.accepts($0.record.entityKind) }) else {
            throw ClipboardSyncError.invalidPayload
        }
        let records = try uploads.map { upload -> DeviceSyncRelayRecord in
            var record = upload.record
            record.recordSignature = try DeviceSyncRecordSigning.sign(
                record,
                privateKey: identity.signingPrivateKey
            )
            return DeviceSyncRelayRecord(
                record: record,
                signerDeviceIdentifier: state.deviceIdentifier,
                signingPublicKeyDER: identity.signingPublicKeyDER,
                revision: nil
            )
        }
        try validateOperation(operationEpoch)
        let response: DeviceSyncPushResponse = try await api.send(
            path: "v1/sync/records/push",
            body: DeviceSyncPushRequest(idempotencyKey: UUID().uuidString.lowercased(), records: records),
            authorization: .device(state: state, signingPrivateKey: identity.signingPrivateKey)
        )
        try validateOperation(operationEpoch)
        guard response.results.count == uploads.count else { throw ClipboardCloudSyncError.partialFailure }
        return response.results.map { result in
            ClipboardSyncPushResult(
                recordName: result.recordName,
                transportRevision: String(result.revision),
                transportMetadata: Self.encodeCursor(result.revision)
            )
        }
    }

    func pull() async throws -> ClipboardSyncPullBatch {
        let operationEpoch = try beginOperation()
        try await prepare(operationEpoch: operationEpoch)
        try validateOperation(operationEpoch)
        var collected: [ClipboardSyncPulledRecord] = []
        var nextCursor = cursor ?? 0
        var unreadableCount = 0
        repeat {
            try validateOperation(operationEpoch)
            let response: DeviceSyncPullResponse = try await api.send(
                path: "v1/sync/records/pull",
                body: DeviceSyncPullRequest(cursor: nextCursor, limit: 200, channel: channel),
                authorization: .device(state: state, signingPrivateKey: identity.signingPrivateKey)
            )
            try validateOperation(operationEpoch)
            unreadableCount += response.unreadableRecordCount
            for wire in response.records {
                guard channel.accepts(wire.record.entityKind),
                      wire.signerDeviceIdentifier != state.deviceIdentifier || wire.signingPublicKeyDER == identity.signingPublicKeyDER,
                      let signature = wire.record.recordSignature,
                      DeviceSyncRecordSigning.verify(
                        wire.record,
                        signature: signature,
                        publicKeyDER: wire.signingPublicKeyDER
                      ),
                      let revision = wire.revision
                else {
                    unreadableCount += 1
                    continue
                }
                collected.append(ClipboardSyncPulledRecord(
                    record: wire.record,
                    transportRevision: String(revision),
                    transportMetadata: Self.encodeCursor(revision)
                ))
            }
            nextCursor = response.cursor
            if !response.hasMore { break }
        } while collected.count < 1_000
        try validateOperation(operationEpoch)
        if unreadableCount > 0 {
            // Nothing usable at all points at the server or the group, not at single records.
            guard !collected.isEmpty else { throw DeviceSyncError.invalidServerResponse }
            DisplayPilotLog.clipboard.error(
                "Device sync skipped unreadable records: count \(unreadableCount, privacy: .public)"
            )
        }
        pendingCursor = nextCursor
        return ClipboardSyncPullBatch(records: collected, externallyDeletedRecordNames: [])
    }

    func acknowledgePull() async throws {
        let operationEpoch = try beginOperation()
        guard let pendingCursor else { return }
        try await cursorWriter(Self.encodeCursor(pendingCursor))
        try validateOperation(operationEpoch)
        cursor = pendingCursor
        let _: DeviceSyncEmptyResponse = try await api.send(
            path: "v1/sync/records/acknowledge",
            body: DeviceSyncAcknowledgeRequest(cursor: pendingCursor, channel: channel),
            authorization: .device(state: state, signingPrivateKey: identity.signingPrivateKey)
        )
        try validateOperation(operationEpoch)
        self.pendingCursor = nil
    }

    func suspend() {
        operationEpoch &+= 1
        isSuspended = true
        pendingCursor = nil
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

    private static func encodeCursor(_ cursor: Int64) -> Data { Data(String(cursor).utf8) }

    private static func decodeCursor(_ data: Data) -> Int64? {
        Int64(String(decoding: data, as: UTF8.self))
    }
}

private extension DeviceSyncRecordChannel {
    func accepts(_ kind: ClipboardSyncEntityKind) -> Bool {
        switch self {
        case .library:
            kind != .protectedVaultRecord
        case .protectedVault:
            kind == .protectedVaultRecord
        }
    }
}
