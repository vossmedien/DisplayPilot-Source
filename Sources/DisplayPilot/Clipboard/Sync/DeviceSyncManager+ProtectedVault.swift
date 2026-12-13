import Foundation

extension DeviceSyncManager {
    func makeProtectedVaultTransport(
        repository: any ClipboardRepositoryAccess
    ) async throws -> (any ClipboardSyncTransport, any ClipboardSyncCryptographic, String, Int) {
        guard let api, let state = try await credentials.localState() else {
            throw ClipboardSyncProviderSelectionError.deviceGroupMissing
        }
        let identity = try await credentials.identity()
        let scope = ClipboardSyncScope.displayPilotVault(groupIdentifier: state.groupIdentifier)
        let crypto = DeviceClipboardSyncCryptoService(
            state: state,
            keyStore: keyStore,
            credentials: credentials
        )
        let transport = DisplayPilotDeviceSyncTransport(
            api: api,
            state: state,
            identity: identity,
            channel: .protectedVault,
            scope: scope,
            cursorReader: { try await repository.syncMetadata(scope: scope, for: "relayCursor") },
            cursorWriter: { try await repository.setSyncMetadata($0, scope: scope, for: "relayCursor") }
        )
        return (transport, crypto, state.deviceIdentifier, state.keyEpoch)
    }
}
