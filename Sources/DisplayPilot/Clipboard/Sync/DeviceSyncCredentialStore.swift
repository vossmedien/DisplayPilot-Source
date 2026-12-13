import CryptoKit
import Foundation
import Security

actor DeviceSyncCredentialStore {
    private static let keyByteCount = 32
    let keyStore: any ClipboardKeyStoring
    let encoder = PropertyListEncoder()
    let decoder = PropertyListDecoder()
    nonisolated let mutationSerializer = DeviceSyncCredentialMutationSerializer()

    init(keyStore: any ClipboardKeyStoring = KeychainClipboardKeyStore()) {
        self.keyStore = keyStore
        encoder.outputFormat = .binary
    }

    func localState() async throws -> DeviceSyncLocalState? {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try Task.checkCancellation()
        return try await localStateAssumingMutationLock()
    }

    func localStateAssumingMutationLock() async throws -> DeviceSyncLocalState? {
        guard let data = try await keyStore.data(for: .deviceSyncState) else { return nil }
        let value = try decoder.decode(DeviceSyncLocalState.self, from: data)
        guard value.version == DeviceSyncLocalState.currentVersion else { throw DeviceSyncError.invalidServerResponse }
        return value
    }

    func makeNewGroup(
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {
            try Task.checkCancellation()
        }
    ) async throws -> (DeviceSyncLocalState, DeviceSyncKeyBundle) {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try mutationIsCurrent()
        _ = try await identityAssumingMutationLock()
        let groupIdentifier = UUID().uuidString.lowercased()
        let bundle = DeviceSyncKeyBundle(
            groupIdentifier: groupIdentifier,
            namingKey: try randomData(count: Self.keyByteCount),
            encryptionKey: try randomData(count: Self.keyByteCount),
            keyEpoch: 1,
            recoveryCredential: try randomData(count: Self.keyByteCount).base64URLEncodedString()
        )
        let state = DeviceSyncLocalState(
            groupIdentifier: groupIdentifier,
            deviceIdentifier: UUID().uuidString.lowercased(),
            deviceCredential: try randomData(count: Self.keyByteCount).base64URLEncodedString(),
            recoveryCredential: bundle.recoveryCredential,
            keyEpoch: bundle.keyEpoch,
            previousKeyEpoch: nil
        )
        try await persistWithRollbackAssumingMutationLock([
            (.deviceSyncNamingKey, bundle.namingKey),
            (.deviceSyncMaster, bundle.encryptionKey),
            (.deviceSyncState, try encoder.encode(state)),
            (.deviceSyncActivation, Data("pending:\(state.groupIdentifier)".utf8))
        ], validating: mutationIsCurrent)
        return (state, bundle)
    }

    func save(
        bundle: DeviceSyncKeyBundle,
        state: DeviceSyncLocalState,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {
            try Task.checkCancellation()
        }
    ) async throws {
        guard bundle.groupIdentifier == state.groupIdentifier,
              bundle.keyEpoch == state.keyEpoch,
              bundle.namingKey.count == Self.keyByteCount,
              bundle.encryptionKey.count == Self.keyByteCount
        else { throw DeviceSyncError.invalidServerResponse }
        try await persistWithRollback([
            (.deviceSyncNamingKey, bundle.namingKey),
            (.deviceSyncMaster, bundle.encryptionKey),
            (.deviceSyncState, try encoder.encode(state))
        ], validating: mutationIsCurrent)
    }

    func currentBundle() async throws -> DeviceSyncKeyBundle {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try Task.checkCancellation()
        return try await currentBundleAssumingMutationLock()
    }

    private func currentBundleAssumingMutationLock() async throws -> DeviceSyncKeyBundle {
        guard let state = try await localStateAssumingMutationLock(),
              let naming = try await keyStore.data(for: .deviceSyncNamingKey),
              let encryption = try await keyStore.data(for: .deviceSyncMaster)
        else { throw DeviceSyncError.notConfigured }
        return DeviceSyncKeyBundle(
            groupIdentifier: state.groupIdentifier,
            namingKey: naming,
            encryptionKey: encryption,
            keyEpoch: state.keyEpoch,
            recoveryCredential: state.recoveryCredential
        )
    }

    func rotateKey() async throws -> DeviceSyncKeyBundle {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try Task.checkCancellation()
        var state = try await requiredStateAssumingMutationLock()
        guard let current = try await keyStore.data(for: .deviceSyncMaster) else {
            throw DeviceSyncError.notConfigured
        }
        state.previousKeyEpoch = state.keyEpoch
        state.keyEpoch += 1
        let next = try randomData(count: Self.keyByteCount)
        try await persistWithRollbackAssumingMutationLock([
            (.deviceSyncPreviousMaster, current),
            (.deviceSyncMaster, next),
            (.deviceSyncState, try encoder.encode(state))
        ], validating: { try Task.checkCancellation() })
        return try await currentBundleAssumingMutationLock()
    }

    func makeRotatedBundle() async throws -> DeviceSyncKeyBundle {
        let current = try await currentBundle()
        return DeviceSyncKeyBundle(
            groupIdentifier: current.groupIdentifier,
            namingKey: current.namingKey,
            encryptionKey: try randomData(count: Self.keyByteCount),
            keyEpoch: current.keyEpoch + 1,
            recoveryCredential: try randomData(count: Self.keyByteCount).base64URLEncodedString()
        )
    }

    func commitRotation(
        _ bundle: DeviceSyncKeyBundle,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {
            try Task.checkCancellation()
        }
    ) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try mutationIsCurrent()
        var state = try await requiredStateAssumingMutationLock()
        guard bundle.groupIdentifier == state.groupIdentifier,
              bundle.keyEpoch == state.keyEpoch + 1,
              let current = try await keyStore.data(for: .deviceSyncMaster)
        else { throw DeviceSyncError.keyEpochUnavailable }
        state.previousKeyEpoch = state.keyEpoch
        state.keyEpoch = bundle.keyEpoch
        state.recoveryCredential = bundle.recoveryCredential
        try await persistWithRollbackAssumingMutationLock([
            (.deviceSyncPreviousMaster, current),
            (.deviceSyncMaster, bundle.encryptionKey),
            (.deviceSyncState, try encoder.encode(state))
        ], validating: mutationIsCurrent)
    }

    func installNewerBundle(
        _ bundle: DeviceSyncKeyBundle,
        validating mutationIsCurrent: @escaping @Sendable () throws -> Void = {
            try Task.checkCancellation()
        }
    ) async throws {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try mutationIsCurrent()
        var state = try await requiredStateAssumingMutationLock()
        guard bundle.groupIdentifier == state.groupIdentifier,
              bundle.keyEpoch > state.keyEpoch,
              let current = try await keyStore.data(for: .deviceSyncMaster)
        else { throw DeviceSyncError.keyEpochUnavailable }
        state.previousKeyEpoch = state.keyEpoch
        state.keyEpoch = bundle.keyEpoch
        state.recoveryCredential = bundle.recoveryCredential
        try await persistWithRollbackAssumingMutationLock([
            (.deviceSyncPreviousMaster, current),
            (.deviceSyncNamingKey, bundle.namingKey),
            (.deviceSyncMaster, bundle.encryptionKey),
            (.deviceSyncState, try encoder.encode(state))
        ], validating: mutationIsCurrent)
    }

    func recoveryCode() async throws -> String {
        let bundle = try await currentBundle()
        let data = try encoder.encode(bundle)
        let checksum = Data(SHA256.hash(data: data).prefix(8))
        return "DPR1.\((data + checksum).base64URLEncodedString())"
    }

    func decodeRecoveryCode(_ code: String) throws -> DeviceSyncKeyBundle {
        let components = code.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard components.count == 2,
              components[0] == "DPR1",
              let combined = Data(base64URL: String(components[1])),
              combined.count > 8
        else { throw ClipboardSyncError.invalidRecoveryCode }
        let payload = combined.dropLast(8)
        let checksum = combined.suffix(8)
        guard Data(SHA256.hash(data: payload).prefix(8)) == Data(checksum) else {
            throw ClipboardSyncError.invalidRecoveryCode
        }
        let bundle = try decoder.decode(DeviceSyncKeyBundle.self, from: payload)
        guard bundle.version == DeviceSyncKeyBundle.currentVersion,
              bundle.namingKey.count == Self.keyByteCount,
              bundle.encryptionKey.count == Self.keyByteCount
        else { throw ClipboardSyncError.invalidRecoveryCode }
        return bundle
    }

    private func requiredStateAssumingMutationLock() async throws -> DeviceSyncLocalState {
        guard let state = try await localStateAssumingMutationLock() else {
            throw DeviceSyncError.notConfigured
        }
        return state
    }

    private func randomData(count: Int) throws -> Data {
        var result = Data(count: count)
        let status = result.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw ClipboardKeyStoreError.randomGeneration(status) }
        return result
    }
}
