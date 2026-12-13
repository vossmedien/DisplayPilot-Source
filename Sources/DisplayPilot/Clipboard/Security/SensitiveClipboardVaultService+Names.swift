import Foundation

extension SensitiveClipboardVaultService {
    /// Renames only a still-authenticated envelope, without prompting or opening
    /// private keys in the background. A lock during the public-key await cancels it.
    func rename(id: String, name: String?) async throws -> SensitiveClipboardVaultRecord {
        let value = try ClipboardItemName.normalized(name)
        try Task.checkCancellation()
        guard cacheResetDepth == 0, hasAuthenticatedSnapshot,
              authenticatedRecordsByID[id] != nil else { throw SensitiveClipboardVaultError.authenticationFailed }
        let generation = cacheGeneration
        let publicKey = try await sealingKeyProvider.sealingPublicKeyDER()
        try Task.checkCancellation()
        guard isCacheGenerationCurrent(generation), hasAuthenticatedSnapshot else { throw CancellationError() }
        var file = try sealedFile()
        guard authenticatedSnapshotMatches(file),
              let authenticated = authenticatedRecordsByID[id],
              let index = file.records.firstIndex(where: { $0.id == id }) else {
            invalidateAuthenticatedSnapshot()
            throw SensitiveClipboardVaultError.authenticationFailed
        }
        var updated = authenticated.record
        guard updated.customName?.value != value else { return updated }
        let previousClock = updated.customName?.version.logicalClock ?? 0
        updated.customName = try ClipboardItemName(value: value, version: ClipboardSyncVersion(
            modifiedAt: Date(), logicalClock: previousClock == Int64.max ? Int64.max : previousClock + 1,
            originDeviceIdentifier: id
        ))
        let envelope = try SensitiveClipboardVaultSealedCrypto.seal(updated, publicKeyDER: publicKey)
        file.records[index] = envelope
        try Task.checkCancellation()
        try writeSealed(file)
        authenticatedRecordsByID[id] = AuthenticatedRecord(record: updated, envelope: envelope)
        // Automatic capture cannot reopen named ciphertext after a lock. Retain
        // it until authenticated deduplication can merge the name into a recopy.
        automaticRecordIDsByDigest.removeValue(forKey: contentDigest(updated.text))
        return updated
    }
}
