import CryptoKit
import Foundation
import Security

extension ClipboardSyncCryptoService {
    func recordName(
        entityKind: ClipboardSyncEntityKind,
        entityIdentifier: String
    ) async throws -> String {
        let accessEpoch = try beginKeyAccess()
        return try await recordName(
            entityKind: entityKind,
            entityIdentifier: entityIdentifier,
            accessEpoch: accessEpoch
        )
    }

    func recordName(
        entityKind: ClipboardSyncEntityKind,
        entityIdentifier: String,
        accessEpoch: UInt64
    ) async throws -> String {
        let value = Data("record|\(entityKind.rawValue)|\(entityIdentifier)".utf8)
        let digest = HMAC<SHA256>.authenticationCode(
            for: value,
            using: try await derivedKey(
                purpose: "record-name",
                usesNamingKey: true,
                accessEpoch: accessEpoch
            )
        )
        try validateKeyAccess(accessEpoch)
        return "dp1_\(entityKind.rawValue)_\(hex(Data(digest.prefix(20))))"
    }

    func deviceTag(for deviceIdentifier: String) async throws -> String {
        let accessEpoch = try beginKeyAccess()
        return try await deviceTag(for: deviceIdentifier, accessEpoch: accessEpoch)
    }

    func deviceTag(for deviceIdentifier: String, accessEpoch: UInt64) async throws -> String {
        let digest = HMAC<SHA256>.authenticationCode(
            for: Data("device|\(deviceIdentifier)".utf8),
            using: try await derivedKey(
                purpose: "device-tag",
                usesNamingKey: true,
                accessEpoch: accessEpoch
            )
        )
        try validateKeyAccess(accessEpoch)
        return hex(Data(digest.prefix(12)))
    }

    func keyFingerprint() async throws -> String {
        let accessEpoch = try beginKeyAccess()
        let digest = HMAC<SHA256>.authenticationCode(
            for: Data("DisplayPilot sync key fingerprint".utf8),
            using: try await namingKey(accessEpoch: accessEpoch)
        )
        try validateKeyAccess(accessEpoch)
        return hex(Data(digest.prefix(6))).uppercased()
    }

    func recoveryCode() async throws -> String {
        let accessEpoch = try beginKeyAccess()
        let keyData = try await masterKeyData(accessEpoch: accessEpoch)
        try validateKeyAccess(accessEpoch)
        let checksum = Data(SHA256.hash(data: keyData).prefix(Self.checksumByteCount))
        return grouped(hex(keyData + checksum).uppercased())
    }

    func importRecoveryCode(_ value: String) async throws {
        let data = try decodedRecoveryKey(value)
        let accessEpoch = invalidateKeyAccess()
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try validateKeyAccess(accessEpoch)
        let original = try await keyStore.data(for: keyIdentifier)
        try validateKeyAccess(accessEpoch)
        do {
            try await keyStore.setData(data, for: keyIdentifier)
            try validateKeyAccess(accessEpoch)
            cachedMasterKey = SymmetricKey(data: data)
        } catch let operationError {
            cachedMasterKey = nil
            cachedNamingKey = nil
            try await restoreKey(original, identifier: keyIdentifier)
            throw operationError
        }
    }

    func clearCachedKey() async {
        _ = invalidateKeyAccess()
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        _ = invalidateKeyAccess()
    }

    func eraseSyncKey() async throws {
        let accessEpoch = invalidateKeyAccess()
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try validateKeyAccess(accessEpoch)
        try await keyStore.removeData(for: keyIdentifier)
        try validateKeyAccess(accessEpoch)
    }

    func beginKeyAccess() throws -> UInt64 {
        try Task.checkCancellation()
        return keyAccessEpoch
    }

    func validateKeyAccess(_ accessEpoch: UInt64) throws {
        try Task.checkCancellation()
        guard accessEpoch == keyAccessEpoch else { throw CancellationError() }
    }

    func derivedKey(
        purpose: String,
        usesNamingKey: Bool = false,
        accessEpoch: UInt64
    ) async throws -> SymmetricKey {
        let input = try await (usesNamingKey
            ? namingKey(accessEpoch: accessEpoch)
            : masterKey(accessEpoch: accessEpoch))
        try validateKeyAccess(accessEpoch)
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: input,
            salt: Data("DisplayPilot.Clipboard.Sync.v1".utf8),
            info: Data(purpose.utf8),
            outputByteCount: Self.keyByteCount
        )
    }

    private func masterKey(accessEpoch: UInt64) async throws -> SymmetricKey {
        try validateKeyAccess(accessEpoch)
        if let cachedMasterKey { return cachedMasterKey }
        let data = try await masterKeyData(accessEpoch: accessEpoch)
        try validateKeyAccess(accessEpoch)
        let key = SymmetricKey(data: data)
        cachedMasterKey = key
        return key
    }

    private func namingKey(accessEpoch: UInt64) async throws -> SymmetricKey {
        try validateKeyAccess(accessEpoch)
        if namingKeyIdentifier == keyIdentifier {
            return try await masterKey(accessEpoch: accessEpoch)
        }
        if let cachedNamingKey { return cachedNamingKey }
        guard let data = try await readKeyData(
            for: namingKeyIdentifier,
            accessEpoch: accessEpoch
        ), data.count == Self.keyByteCount else { throw ClipboardSyncError.keyUnavailable }
        try validateKeyAccess(accessEpoch)
        let key = SymmetricKey(data: data)
        cachedNamingKey = key
        return key
    }

    private func masterKeyData(accessEpoch: UInt64) async throws -> Data {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try validateKeyAccess(accessEpoch)
        if let existing = try await keyStore.data(for: keyIdentifier) {
            try validateKeyAccess(accessEpoch)
            guard existing.count == Self.keyByteCount else {
                throw ClipboardKeyStoreError.invalidKeyLength
            }
            return existing
        }
        try validateKeyAccess(accessEpoch)
        guard createsMissingKey else { throw ClipboardSyncError.keyUnavailable }
        var bytes = Data(count: Self.keyByteCount)
        let status = bytes.withUnsafeMutableBytes { buffer in
            SecRandomCopyBytes(kSecRandomDefault, buffer.count, buffer.baseAddress!)
        }
        guard status == errSecSuccess else { throw ClipboardKeyStoreError.randomGeneration(status) }
        do {
            try await keyStore.setData(bytes, for: keyIdentifier)
            try validateKeyAccess(accessEpoch)
            return bytes
        } catch let operationError {
            try await keyStore.removeData(for: keyIdentifier)
            throw operationError
        }
    }

    private func readKeyData(
        for identifier: ClipboardKeyIdentifier,
        accessEpoch: UInt64
    ) async throws -> Data? {
        await mutationSerializer.acquire()
        defer { mutationSerializer.release() }
        try validateKeyAccess(accessEpoch)
        let data = try await keyStore.data(for: identifier)
        try validateKeyAccess(accessEpoch)
        return data
    }

    private func restoreKey(_ data: Data?, identifier: ClipboardKeyIdentifier) async throws {
        if let data {
            try await keyStore.setData(data, for: identifier)
        } else {
            try await keyStore.removeData(for: identifier)
        }
    }

}
