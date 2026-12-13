import Foundation

extension SensitiveClipboardVaultService {
    struct AuthenticatedRecord: Sendable {
        let record: SensitiveClipboardVaultRecord
        let envelope: SensitiveClipboardVaultSealedRecord

        func matches(_ current: SensitiveClipboardVaultSealedRecord) -> Bool {
            envelope.id == current.id && envelope.createdAt == current.createdAt
                && envelope.ephemeralPublicKeyDER == current.ephemeralPublicKeyDER
                && envelope.combinedCiphertext == current.combinedCiphertext
        }
    }

    /// Records a completed replay without admitting new content or unlocking the vault.
    func recordCopy(id: String, at: Date) async throws -> SensitiveClipboardVaultRecord? {
        try Task.checkCancellation()
        guard cacheResetDepth == 0, authenticatedRecordsByID[id] != nil else { return nil }
        let generation = cacheGeneration
        let publicKey = try await sealingKeyProvider.sealingPublicKeyDER()
        try Task.checkCancellation()
        guard isCacheGenerationCurrent(generation),
              let authenticated = authenticatedRecordsByID[id] else { return nil }
        var file = try sealedFile()
        guard let current = file.records.first(where: { $0.id == id }),
              authenticated.matches(current) else {
            forgetCachedRecord(id: id)
            return nil
        }
        let previous = authenticated.record
        let updated = SensitiveClipboardVaultRecord(
            id: previous.id,
            text: previous.text,
            title: previous.title,
            customName: previous.customName,
            sourceExtensionID: previous.sourceExtensionID,
            sourceWebURL: previous.sourceWebURL,
            createdAt: max(at, file.records.map(\.createdAt).max() ?? at),
            origin: previous.origin
        )
        let envelope = try SensitiveClipboardVaultSealedCrypto.seal(updated, publicKeyDER: publicKey)
        file.records.removeAll { $0.id == id }
        file.records.insert(envelope, at: 0)
        try Task.checkCancellation()
        try writeSealed(file)
        authenticatedRecordsByID[id] = AuthenticatedRecord(record: updated, envelope: envelope)
        // A copy is not a capture: only automatically captured content may be
        // recognised and displaced by later automatic captures.
        if updated.origin == .automatic, updated.customName == nil {
            automaticRecordIDsByDigest[contentDigest(updated.text)] = id
        } else {
            automaticRecordIDsByDigest.removeValue(forKey: contentDigest(updated.text))
        }
        return updated
    }
}
