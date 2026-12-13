import Foundation

extension SQLiteClipboardRepository {
    func renameItem(itemID: String, name: String?, deviceIdentifier: String) async throws -> ClipboardItem {
        let value = try ClipboardItemName.normalized(name)
        return try await withSerializedMutation {
            try Task.checkCancellation()
            guard var item = try await self.item(id: itemID) else { throw ClipboardLibraryError.itemUnavailable }
            guard item.customName?.value != value else { return item }
            let connection = try preparedConnection()
            let version = try connection.transaction {
                try advanceSyncLogicalClock(toAtLeast: item.customName?.version.logicalClock ?? 0, connection: connection)
                return ClipboardSyncVersion(
                    modifiedAt: Date(), logicalClock: try nextSyncLogicalClock(connection: connection),
                    originDeviceIdentifier: deviceIdentifier
                )
            }
            item.customName = try ClipboardItemName(value: value, version: version)
            let fingerprint = try await fingerprint(for: item)
            try await persist(item, fingerprint: fingerprint, connection: connection)
            return item
        }
    }

    /// A later copy on this Mac must not discard an explicit name arriving on an
    /// older history envelope. Merge this field without replaying the old payload.
    func mergeNameFromOlderRemote(_ payload: ClipboardSyncPayload, scope: ClipboardSyncScope, recordName: String) async throws {
        guard let body = payload.body, body.count <= 250 * 1_024 * 1_024 else { return }
        let remote = try PropertyListDecoder().decode(ClipboardItem.self, from: body)
        guard remote.id == payload.entityIdentifier else { throw ClipboardSyncError.metadataMismatch }
        guard let name = remote.customName else { return }
        let connection = try preparedConnection()
        let mappedID = try syncLedgerEntry(scope: scope, recordName: recordName)?.localEntityIdentifier
        let fingerprint = try await fingerprint(for: remote)
        let identifier = try mappedID ?? itemID(forFingerprint: fingerprint, connection: connection) ?? remote.id
        guard var local = try await item(id: identifier),
              ClipboardContentIdentity().digest(for: local) == ClipboardContentIdentity().digest(for: remote),
              ClipboardItemName.newest([local.customName, name]) != local.customName else { return }
        local.customName = name
        try advanceSyncLogicalClock(toAtLeast: name.version.logicalClock, connection: connection)
        try await persist(local, fingerprint: fingerprint, connection: connection)
    }
}
