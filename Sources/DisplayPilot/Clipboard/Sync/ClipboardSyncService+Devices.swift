import Foundation

extension ClipboardSyncService {
    func publishLocalDevice(alias: String, appVersion: String) async throws {
        let operationEpoch = try beginOperation()
        let device = ClipboardSyncDevice(
            id: localDeviceIdentifier,
            alias: normalizedDeviceAlias(alias),
            lastSeenAt: Date(),
            appVersion: String(appVersion.prefix(40))
        )
        try await uploadMetadata(
            kind: .device,
            identifier: device.id,
            body: try encode(device),
            targetDeviceIdentifier: nil,
            expiresAt: nil,
            operationEpoch: operationEpoch
        )
        try validateOperation(operationEpoch)
        devicesByIdentifier[device.id] = device
    }

    func knownDevices() -> [ClipboardSyncDevice] {
        let cutoff = Date().addingTimeInterval(-30 * 86_400)
        return devicesByIdentifier.values
            .filter { $0.id != localDeviceIdentifier && $0.lastSeenAt >= cutoff }
            .sorted {
                let comparison = $0.alias.localizedCaseInsensitiveCompare($1.alias)
                return comparison == .orderedSame ? $0.id < $1.id : comparison == .orderedAscending
            }
    }

    func send(_ item: ClipboardItem, toDeviceIdentifier identifier: String) async throws {
        let operationEpoch = try beginOperation()
        guard identifier != localDeviceIdentifier,
              knownDevices().contains(where: { $0.id == identifier })
        else { throw ClipboardSyncError.deviceUnavailable }
        let now = Date()
        let handoff = ClipboardSyncHandoff(
            id: UUID().uuidString,
            targetDeviceIdentifier: identifier,
            item: item,
            createdAt: now,
            expiresAt: now.addingTimeInterval(24 * 60 * 60)
        )
        try await uploadMetadata(
            kind: .handoff,
            identifier: handoff.id,
            body: try encode(handoff),
            targetDeviceIdentifier: identifier,
            expiresAt: handoff.expiresAt,
            operationEpoch: operationEpoch
        )
    }

    func receiveDevice(
        _ payload: ClipboardSyncPayload,
        transportRecord: ClipboardSyncPulledRecord,
        operationEpoch: UInt64
    ) async throws {
        try validateOperation(operationEpoch)
        guard try await shouldApplyMetadata(
            payload,
            recordName: transportRecord.record.recordName,
            operationEpoch: operationEpoch
        ) else {
            try await recordMetadata(
                payload,
                transportRecord: transportRecord,
                localEntityIdentifier: nil,
                operationEpoch: operationEpoch
            )
            return
        }
        try validateOperation(operationEpoch)
        if let body = payload.body {
            let device = try decode(ClipboardSyncDevice.self, from: body)
            guard device.id == payload.entityIdentifier else { throw ClipboardSyncError.metadataMismatch }
            devicesByIdentifier[device.id] = device
        } else {
            devicesByIdentifier.removeValue(forKey: payload.entityIdentifier)
        }
        try await recordMetadata(
            payload,
            transportRecord: transportRecord,
            localEntityIdentifier: nil,
            operationEpoch: operationEpoch
        )
    }

    func receiveHandoff(
        _ payload: ClipboardSyncPayload,
        transportRecord: ClipboardSyncPulledRecord,
        operationEpoch: UInt64
    ) async throws {
        try validateOperation(operationEpoch)
        guard try await shouldApplyMetadata(
            payload,
            recordName: transportRecord.record.recordName,
            operationEpoch: operationEpoch
        ) else {
            try await recordMetadata(
                payload,
                transportRecord: transportRecord,
                localEntityIdentifier: nil,
                operationEpoch: operationEpoch
            )
            return
        }
        try validateOperation(operationEpoch)
        guard let body = payload.body else {
            try await recordMetadata(
                payload,
                transportRecord: transportRecord,
                localEntityIdentifier: nil,
                operationEpoch: operationEpoch
            )
            return
        }
        let handoff = try decode(ClipboardSyncHandoff.self, from: body)
        guard handoff.id == payload.entityIdentifier,
              handoff.targetDeviceIdentifier == payload.targetDeviceIdentifier
        else { throw ClipboardSyncError.metadataMismatch }
        guard handoff.targetDeviceIdentifier == localDeviceIdentifier else {
            try await recordMetadata(
                payload,
                transportRecord: transportRecord,
                localEntityIdentifier: nil,
                operationEpoch: operationEpoch
            )
            return
        }
        guard handoff.expiresAt > Date() else {
            try await recordMetadata(
                payload,
                transportRecord: transportRecord,
                localEntityIdentifier: nil,
                operationEpoch: operationEpoch
            )
            try await consumeHandoff(payload, operationEpoch: operationEpoch)
            return
        }
        try validateOperation(operationEpoch)
        let result = try await repository.upsert(handoff.item)
        try validateOperation(operationEpoch)
        try await recordMetadata(
            payload,
            transportRecord: transportRecord,
            localEntityIdentifier: result.itemID,
            operationEpoch: operationEpoch
        )
        try await consumeHandoff(payload, operationEpoch: operationEpoch)
    }

    private func consumeHandoff(_ payload: ClipboardSyncPayload, operationEpoch: UInt64) async throws {
        try await uploadMetadata(
            kind: .handoff,
            identifier: payload.entityIdentifier,
            body: nil,
            targetDeviceIdentifier: payload.targetDeviceIdentifier,
            expiresAt: payload.expiresAt,
            operationEpoch: operationEpoch
        )
    }

    private func uploadMetadata(
        kind: ClipboardSyncEntityKind,
        identifier: String,
        body: Data?,
        targetDeviceIdentifier: String?,
        expiresAt: Date?,
        operationEpoch: UInt64
    ) async throws {
        try validateOperation(operationEpoch)
        let payload = ClipboardSyncPayload(
            entityKind: kind,
            entityIdentifier: identifier,
            syncVersion: ClipboardSyncVersion(
                modifiedAt: Date(),
                logicalClock: try await repository.reserveSyncLogicalClock(),
                originDeviceIdentifier: localDeviceIdentifier
            ),
            body: body,
            targetDeviceIdentifier: targetDeviceIdentifier,
            expiresAt: expiresAt
        )
        try validateOperation(operationEpoch)
        let encrypted = try await crypto.seal(payload)
        try validateOperation(operationEpoch)
        let existing = try await repository.syncLedgerEntry(
            scope: transport.scope,
            recordName: encrypted.recordName
        )
        try validateOperation(operationEpoch)
        let results = try await transport.push([ClipboardSyncUpload(
            record: encrypted,
            transportMetadata: existing?.transportMetadata
        )])
        try validateOperation(operationEpoch)
        guard let result = results.first(where: { $0.recordName == encrypted.recordName }) else {
            throw ClipboardCloudSyncError.partialFailure
        }
        let ledger = ClipboardSyncLedgerEntry(
            scope: transport.scope,
            recordName: encrypted.recordName,
            entityKind: kind,
            entityIdentifier: identifier,
            syncVersion: ClipboardSyncService.transportVersion(
                from: encrypted,
                originDeviceIdentifier: payload.syncVersion.originDeviceIdentifier
            ),
            isDeleted: payload.isDeleted,
            transportRevision: result.transportRevision,
            transportMetadata: result.transportMetadata,
            contentDigest: ClipboardSyncService.digest(encrypted),
            updatedAt: Date()
        )
        try await repository.acknowledgeSyncChange(ClipboardSyncAcknowledgement(
            queueIdentifiers: [],
            ledgerEntry: ledger
        ))
        try validateOperation(operationEpoch)
    }
}
