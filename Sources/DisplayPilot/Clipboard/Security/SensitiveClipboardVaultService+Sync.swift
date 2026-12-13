import CryptoKit
import Foundation

enum ProtectedVaultSyncApplyError: Error {
    case awaitsLegacyVaultUnlock
}

extension SensitiveClipboardVaultService {
    func syncSealedDigests() throws -> [String: Data]? {
        guard try !hasStoredData(at: vaultURL()) else { return nil }
        var result: [String: Data] = [:]
        for envelope in try sealedFile().records {
            guard result[envelope.id] == nil else { throw SensitiveClipboardVaultError.invalidData }
            result[envelope.id] = Data(SHA256.hash(data: envelope.combinedCiphertext))
        }
        return result
    }

    func syncSnapshotIfUnlocked() throws -> [ProtectedVaultSyncLocalRecord]? {
        try Task.checkCancellation()
        guard cacheResetDepth == 0, hasAuthenticatedSnapshot else { return nil }
        guard try !hasStoredData(at: vaultURL()) else {
            invalidateAuthenticatedSnapshot()
            return nil
        }
        let file = try sealedFile()
        guard authenticatedSnapshotMatches(file) else {
            invalidateAuthenticatedSnapshot()
            return nil
        }
        return file.records.compactMap { envelope in
            guard let record = authenticatedRecordsByID[envelope.id]?.record else { return nil }
            return ProtectedVaultSyncLocalRecord(
                record: record,
                sealedDigest: Data(SHA256.hash(data: envelope.combinedCiphertext))
            )
        }
    }

    func applySyncedRecord(_ value: SensitiveClipboardVaultRecord) async throws -> Data {
        try Task.checkCancellation()
        let generation = cacheGeneration
        guard try !hasStoredData(at: vaultURL()) else {
            throw ProtectedVaultSyncApplyError.awaitsLegacyVaultUnlock
        }
        let publicKey = try await sealingKeyProvider.sealingPublicKeyDER()
        guard isCacheGenerationCurrent(generation) else { throw CancellationError() }
        var file = try sealedFile()
        var resolved = value
        // Older devices send no origin. Whatever they send, a record the user
        // saved on this Mac stays user-saved instead of becoming evictable.
        if value.origin == .automatic,
           let local = file.records.first(where: { $0.id == value.id }),
           local.origin == SensitiveClipboardVaultRecord.Origin.userSaved.rawValue {
            resolved.origin = .userSaved
        }
        let envelope = try SensitiveClipboardVaultSealedCrypto.seal(resolved, publicKeyDER: publicKey)
        file.records.removeAll { $0.id == value.id }
        file.records.insert(envelope, at: 0)
        guard file.records.count <= Self.maximumRecords else {
            throw SensitiveClipboardVaultError.storageLimit
        }
        try writeSealed(file)
        invalidateAuthenticatedSnapshot()
        automaticRecordIDsByDigest.removeAll()
        return Data(SHA256.hash(data: envelope.combinedCiphertext))
    }

    func applySyncedDeletion(id: String) throws {
        try Task.checkCancellation()
        guard try !hasStoredData(at: vaultURL()) else {
            throw ProtectedVaultSyncApplyError.awaitsLegacyVaultUnlock
        }
        var file = try sealedFile()
        file.records.removeAll { $0.id == id }
        try writeSealed(file)
        forgetCachedRecord(id: id)
        invalidateAuthenticatedSnapshot()
    }
}
