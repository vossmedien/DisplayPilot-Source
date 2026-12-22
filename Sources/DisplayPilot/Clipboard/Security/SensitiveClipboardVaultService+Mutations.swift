import CryptoKit
import Foundation

extension SensitiveClipboardVaultService {
    func saveAutomatically(
        text: String,
        title: String,
        sourceExtensionID: String,
        sourceWebURL: String? = nil
    ) async throws -> SensitiveClipboardVaultRecord {
        try Task.checkCancellation()
        let storedText = String(text.prefix(200_000))
        let digest = contentDigest(storedText)
        let generation = cacheGeneration
        let mayPopulateCache = cacheResetDepth == 0
        let mayPopulateAuthenticatedSnapshot = mayPopulateCache && hasAuthenticatedSnapshot
        var completed = false
        defer {
            if !completed, isCacheGenerationCurrent(generation) { invalidateAuthenticatedSnapshot() }
        }
        let publicKey = try await sealingKeyProvider.sealingPublicKeyDER()
        try Task.checkCancellation()
        var file = try sealedFile()
        let retainsAuthenticatedSnapshot = mayPopulateAuthenticatedSnapshot
            && isCacheGenerationCurrent(generation)
            && (try? hasStoredData(at: vaultURL())) == false
            && authenticatedSnapshotMatches(file)
        let authenticatedExisting = retainsAuthenticatedSnapshot
            ? authenticatedRecordsByID.values.first(where: { $0.record.text == storedText })?.record : nil
        let existingID = authenticatedExisting?.id ?? automaticRecordIDsByDigest[digest].flatMap { id in
            file.records.contains(where: { $0.id == id }) ? id : nil
        }
        let record = SensitiveClipboardVaultRecord(
            id: existingID ?? UUID().uuidString,
            text: storedText,
            title: title,
            customName: authenticatedExisting?.customName,
            sourceExtensionID: sourceExtensionID,
            sourceWebURL: sourceWebURL,
            // Re-using the id of a record the user saved must not turn it into
            // automatically captured content that a later capture may displace.
            origin: authenticatedExisting?.origin ?? .automatic
        )
        let envelope = try SensitiveClipboardVaultSealedCrypto.seal(record, publicKeyDER: publicKey)
        let insertionID = record.id
        file.records.removeAll { $0.id == insertionID }
        file.records.insert(envelope, at: 0)
        if file.records.count > Self.maximumRecords {
            // Automatic capture may only displace its own records. Anything the
            // user saved or moved in is the only copy and must survive.
            let userSaved = SensitiveClipboardVaultRecord.Origin.userSaved.rawValue
            var overflow = file.records.count - Self.maximumRecords
            var index = file.records.count - 1
            var evicted: [String] = []
            while overflow > 0, index > 0 {
                if file.records[index].origin != userSaved {
                    evicted.append(file.records.remove(at: index).id)
                    overflow -= 1
                }
                index -= 1
            }
            file.noteEvictions(evicted)
            guard overflow == 0 else {
                // Nothing evictable: refuse the capture instead of discarding a
                // user-owned protected record.
                throw SensitiveClipboardVaultError.captureLimitReached
            }
        }
        try Task.checkCancellation()
        try writeSealed(file)
        let retainedIDs = Set(file.records.map(\.id))
        if mayPopulateCache, isCacheGenerationCurrent(generation) {
            automaticRecordIDsByDigest = automaticRecordIDsByDigest.filter { retainedIDs.contains($0.value) }
            if record.origin == .automatic, record.customName == nil {
                automaticRecordIDsByDigest[digest] = record.id
            } else {
                automaticRecordIDsByDigest.removeValue(forKey: digest)
            }
        }
        if retainsAuthenticatedSnapshot {
            authenticatedRecordsByID = authenticatedRecordsByID.filter { retainedIDs.contains($0.key) }
            authenticatedRecordsByID[record.id] = AuthenticatedRecord(record: record, envelope: envelope)
        } else {
            // An older save cannot refresh a snapshot authenticated after its lock boundary.
            invalidateAuthenticatedSnapshot()
        }
        completed = true
        return record
    }

    @discardableResult
    func save(text: String, title: String, sourceExtensionID: String) async throws -> SensitiveClipboardVaultRecord {
        let generation = cacheGeneration
        defer {
            if isCacheGenerationCurrent(generation) { invalidateAuthenticatedSnapshot() }
        }
        let reason = L10n.string(
            "clipboard.vault.auth.save",
            "Vertraulichen Inhalt im geschützten Tresor speichern"
        )
        let key = try await keyProvider.authenticatedKey(reason: reason)
        try Task.checkCancellation()
        guard isCacheGenerationCurrent(generation) else { throw CancellationError() }
        var values = try openLegacy(using: key)
        let storedText = String(text.prefix(200_000))
        let existing = values.first { $0.text == storedText }
        let record = SensitiveClipboardVaultRecord(
            id: existing?.id ?? UUID().uuidString,
            text: storedText,
            title: title,
            customName: existing?.customName,
            sourceExtensionID: sourceExtensionID,
            origin: .userSaved
        )
        values.removeAll { $0.text == record.text }
        values.insert(record, at: 0)
        // The legacy file trims only automatically captured records.
        var evicted: [String] = []
        while values.count > Self.maximumRecords,
              let index = values.lastIndex(where: { $0.origin == .automatic }) {
            evicted.append(values.remove(at: index).id)
        }
        guard values.count <= Self.maximumRecords else {
            throw SensitiveClipboardVaultError.savedRecordsFull
        }
        try Task.checkCancellation()
        if try !evicted.isEmpty && hasStoredData(at: sealedVaultURL()) {
            // Noted first: a failed legacy write then only leaves a harmless extra note.
            var file = try sealedFile()
            file.noteEvictions(evicted)
            try writeSealed(file)
        }
        try writeLegacy(Array(values), using: key)
        return record
    }

    func delete(id: String, reason: String) async throws {
        try await deleteRecords(ids: [id], reason: reason)
    }
}
