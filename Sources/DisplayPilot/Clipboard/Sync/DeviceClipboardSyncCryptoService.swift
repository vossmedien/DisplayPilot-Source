import Foundation

actor DeviceClipboardSyncCryptoService: ClipboardSyncCryptographic {
    private let current: ClipboardSyncCryptoService
    private let previous: ClipboardSyncCryptoService?
    private let state: DeviceSyncLocalState
    private let credentials: DeviceSyncCredentialStore

    init(
        state: DeviceSyncLocalState,
        keyStore: any ClipboardKeyStoring = KeychainClipboardKeyStore(),
        credentials: DeviceSyncCredentialStore
    ) {
        self.state = state
        self.credentials = credentials
        current = ClipboardSyncCryptoService(
            keyStore: keyStore,
            keyIdentifier: .deviceSyncMaster,
            namingKeyIdentifier: .deviceSyncNamingKey,
            keyEpoch: state.keyEpoch,
            createsMissingKey: false
        )
        if let previousEpoch = state.previousKeyEpoch {
            previous = ClipboardSyncCryptoService(
                keyStore: keyStore,
                keyIdentifier: .deviceSyncPreviousMaster,
                namingKeyIdentifier: .deviceSyncNamingKey,
                keyEpoch: previousEpoch,
                createsMissingKey: false
            )
        } else {
            previous = nil
        }
    }

    func seal(_ payload: ClipboardSyncPayload) async throws -> ClipboardEncryptedSyncRecord {
        try await current.seal(payload)
    }

    func open(_ record: ClipboardEncryptedSyncRecord) async throws -> ClipboardSyncPayload {
        if record.keyEpoch == state.keyEpoch { return try await current.open(record) }
        if record.keyEpoch == state.previousKeyEpoch, let previous {
            return try await previous.open(record)
        }
        // Only two epochs are kept, so an older record can never be opened again.
        // A newer one waits for its key.
        if record.keyEpoch < state.keyEpoch { throw ClipboardSyncError.invalidPayload }
        throw DeviceSyncError.keyEpochUnavailable
    }

    func recordName(entityKind: ClipboardSyncEntityKind, entityIdentifier: String) async throws -> String {
        try await current.recordName(entityKind: entityKind, entityIdentifier: entityIdentifier)
    }

    func deviceTag(for deviceIdentifier: String) async throws -> String {
        try await current.deviceTag(for: deviceIdentifier)
    }

    func keyFingerprint() async throws -> String {
        try await current.keyFingerprint()
    }

    func recoveryCode() async throws -> String {
        try await credentials.recoveryCode()
    }

    func importRecoveryCode(_ value: String) async throws {
        _ = try await credentials.decodeRecoveryCode(value)
        throw DeviceSyncError.pairingNotApproved
    }

    func clearCachedKey() async {
        await current.clearCachedKey()
        await previous?.clearCachedKey()
    }

    func eraseSyncKey() async throws {
        try await credentials.clearGroup()
    }
}
