import CryptoKit
import Foundation

enum ProtectedVaultSyncApplyError: Error {
    case awaitsLegacyVaultUnlock
}

struct SensitiveClipboardVaultSyncApplication {
    /// Nil when the vault had no room without displacing entries that must stay.
    var sealedDigest: Data?
    var evictedIDs: [String] = []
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

    func syncEvictedIDs() throws -> Set<String> {
        Set(try sealedFile().evictedIDs ?? [])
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

    func applySyncedRecord(
        _ value: SensitiveClipboardVaultRecord
    ) async throws -> SensitiveClipboardVaultSyncApplication {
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
        // The record is back, so a later deletion of it is the user's again.
        file.evictedIDs?.removeAll { $0 == value.id }
        var evictedIDs: [String] = []
        // Only automatic captures give way; index 0 is the incoming record. Both
        // the record count and the file size are limits.
        while try file.records.count > Self.maximumRecords
            || encoder.encode(file).count > Self.maximumFileBytes {
            guard let index = file.records.lastIndex(where: {
                $0.origin == SensitiveClipboardVaultRecord.Origin.automatic.rawValue
            }), index > 0 else {
                // Throwing here would hold back every later record of the same pull.
                return SensitiveClipboardVaultSyncApplication(sealedDigest: nil)
            }
            let evicted = file.records.remove(at: index).id
            evictedIDs.append(evicted)
            file.noteEvictions([evicted])
        }
        try writeSealed(file)
        invalidateAuthenticatedSnapshot()
        automaticRecordIDsByDigest.removeAll()
        return SensitiveClipboardVaultSyncApplication(
            sealedDigest: Data(SHA256.hash(data: envelope.combinedCiphertext)),
            evictedIDs: evictedIDs
        )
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
