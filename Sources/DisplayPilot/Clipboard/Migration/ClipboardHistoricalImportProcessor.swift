import Foundation

actor ClipboardHistoricalImportProcessor {
    private let repository: any ClipboardRepositoryAccess
    private let classifier: any ClipboardClassifying
    private let itemFactory: ClipboardItemFactory
    private let policy: ClipboardHistoricalImportPolicy
    private let now: @Sendable () -> Date

    init(
        repository: any ClipboardRepositoryAccess,
        localDevice: LocalDeviceIdentity,
        privacyFilter: any ClipboardPrivacyFiltering = ClipboardPrivacyFilter(),
        classifier: any ClipboardClassifying = RuleBasedClipboardClassifier(),
        itemFactory: ClipboardItemFactory = ClipboardItemFactory(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.repository = repository
        self.classifier = classifier
        self.itemFactory = itemFactory
        self.policy = ClipboardHistoricalImportPolicy(
            localDevice: localDevice,
            privacyFilter: privacyFilter,
            now: now
        )
        self.now = now
    }

    func importEntries(
        _ entries: [PasteHistoryEntryDescriptor],
        settings rawSettings: ClipboardSettings,
        appliesRetention: Bool = true
    ) async throws -> ClipboardHistoricalImportResult {
        let settings = try policy.importSettings(from: rawSettings)
        try await repository.prepare()

        var result = ClipboardHistoricalImportResult(
            importedCount: 0,
            duplicateCount: 0,
            rejectedCount: 0,
            failedCount: 0
        )
        let expirationDate = appliesRetention
            ? settings.retention.expirationDate(relativeTo: now())
            : nil
        let evaluated = try policy.acceptedEntries(
            from: entries,
            settings: settings,
            appliesRetention: appliesRetention
        )
        result.rejectedCount = evaluated.rejectedCount
        for entry in evaluated.entries.sorted(by: { $0.occurredAt > $1.occurredAt }) {
            let candidate = policy.candidate(from: entry)
            do {
                let classifications = await classifier.classifications(for: candidate)
                var item = itemFactory.makeItem(from: candidate, classifications: classifications)
                item.collectionIDs = entry.collectionIDs
                let upsert = try await repository.importHistorical(item)
                if !entry.collectionIDs.isEmpty,
                   let stored = try await repository.item(id: upsert.itemID) {
                    let memberships = stored.collectionIDs.union(entry.collectionIDs)
                    if memberships != stored.collectionIDs {
                        _ = try await repository.updateOrganization(
                            itemID: stored.id,
                            isPinned: stored.isPinned,
                            collectionIDs: memberships
                        )
                    }
                }
                if upsert.wasInserted {
                    result.importedCount += 1
                } else {
                    result.duplicateCount += 1
                }
            } catch {
                result.failedCount += 1
            }
        }
        _ = try await repository.cleanup(
            expiredBefore: expirationDate,
            maximumStorageBytes: settings.maximumStorageBytes
        )
        return result
    }

}
