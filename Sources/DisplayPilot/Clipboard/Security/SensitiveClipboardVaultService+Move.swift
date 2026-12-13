import Foundation

extension SensitiveClipboardVaultService {
    /// Reports how many records and bytes a planned move still fits without
    /// dropping existing vault content. Texts that already exist are not
    /// counted again.
    func moveCapacity(for texts: [String]) async throws -> SensitiveClipboardVaultMoveCapacity {
        let file = try sealedFile()
        let storedBytes = (try? vaultData(at: sealedVaultURL())?.count) ?? 0
        let knownDigests = Set(authenticatedRecordsByID.values.map {
            contentDigest($0.record.text)
        })
        var seen = Set<Data>()
        var newTexts: [String] = []
        for text in texts {
            let bounded = SensitiveClipboardVaultRecord.boundedText(text)
            let digest = contentDigest(bounded)
            guard !knownDigests.contains(digest), seen.insert(digest).inserted else { continue }
            newTexts.append(bounded)
        }
        return SensitiveClipboardVaultMoveCapacity(
            freeSlots: max(0, Self.maximumRecords - file.records.count),
            freeBytes: max(0, Self.maximumFileBytes - storedBytes),
            newRecordCount: newTexts.count,
            requiredBytes: estimatedSealedBytes(for: newTexts)
        )
    }

    /// Stores all drafts of a move in one atomic write. Either every record is
    /// protected or none is: nothing is evicted, nothing is truncated, and a
    /// write that would exceed the file limit is rejected before touching disk.
    func saveForMove(
        _ drafts: [SensitiveClipboardVaultMoveDraft]
    ) async throws -> [SensitiveClipboardVaultRecord] {
        guard !drafts.isEmpty else { return [] }
        try Task.checkCancellation()
        for draft in drafts {
            guard SensitiveClipboardVaultRecord.fitsUnboundedText(draft.text) else {
                throw SensitiveClipboardVaultError.contentTooLarge
            }
        }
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

        // Resolve duplicates first so the capacity check sees the real growth.
        var planned: [(record: SensitiveClipboardVaultRecord, isNew: Bool)] = []
        var seenDigests = Set<Data>()
        for draft in drafts {
            let digest = contentDigest(draft.text)
            guard seenDigests.insert(digest).inserted else { continue }
            let authenticatedExisting = retainsAuthenticatedSnapshot
                ? authenticatedRecordsByID.values.first(where: { $0.record.text == draft.text })?.record
                : nil
            let existingID = authenticatedExisting?.id ?? automaticRecordIDsByDigest[digest].flatMap { id in
                file.records.contains(where: { $0.id == id }) ? id : nil
            }
            planned.append((
                SensitiveClipboardVaultRecord(
                    id: existingID ?? UUID().uuidString,
                    text: draft.text,
                    title: draft.title,
                    customName: authenticatedExisting?.customName,
                    sourceExtensionID: draft.sourceExtensionID,
                    sourceWebURL: draft.sourceWebURL,
                    origin: .userSaved
                ),
                existingID == nil
            ))
        }
        let newCount = planned.filter(\.isNew).count
        guard file.records.count + newCount <= Self.maximumRecords else {
            throw SensitiveClipboardVaultError.storageFull(
                freeSlots: max(0, Self.maximumRecords - file.records.count)
            )
        }

        var envelopes: [SensitiveClipboardVaultSealedRecord] = []
        for entry in planned {
            try Task.checkCancellation()
            envelopes.append(try SensitiveClipboardVaultSealedCrypto.seal(
                entry.record,
                publicKeyDER: publicKey
            ))
        }
        let newIDs = Set(planned.map(\.record.id))
        file.records.removeAll { newIDs.contains($0.id) }
        file.records.insert(contentsOf: envelopes.reversed(), at: 0)
        // A move never trims: capacity was proven above.
        guard file.records.count <= Self.maximumRecords else {
            throw SensitiveClipboardVaultError.storageFull(freeSlots: 0)
        }
        let encoded = try encoder.encode(file)
        guard encoded.count <= Self.maximumFileBytes else {
            // Reject before writing so the previous vault stays a consistent copy.
            throw SensitiveClipboardVaultError.storageLimit
        }
        try Task.checkCancellation()
        try writeSealed(file)

        let retainedIDs = Set(file.records.map(\.id))
        if mayPopulateCache, isCacheGenerationCurrent(generation) {
            automaticRecordIDsByDigest = automaticRecordIDsByDigest.filter { retainedIDs.contains($0.value) }
            for entry in planned where entry.record.customName == nil {
                automaticRecordIDsByDigest.removeValue(forKey: contentDigest(entry.record.text))
            }
        }
        if retainsAuthenticatedSnapshot {
            authenticatedRecordsByID = authenticatedRecordsByID.filter { retainedIDs.contains($0.key) }
            for (record, envelope) in zip(planned.map(\.record), envelopes) {
                authenticatedRecordsByID[record.id] = AuthenticatedRecord(
                    record: record,
                    envelope: envelope
                )
            }
        } else {
            invalidateAuthenticatedSnapshot()
        }
        completed = true
        return planned.map(\.record)
    }

    /// Conservative size estimate for the pre-flight capacity check. The
    /// authoritative limit is enforced on the encoded file in `saveForMove`.
    func estimatedSealedBytes(for texts: [String]) -> Int {
        texts.reduce(0) { total, text in
            // Ciphertext, GCM tag, ephemeral key, record id and property-list
            // overhead, with headroom for the envelope's origin marker.
            total + text.utf8.count + 700
        }
    }
}
