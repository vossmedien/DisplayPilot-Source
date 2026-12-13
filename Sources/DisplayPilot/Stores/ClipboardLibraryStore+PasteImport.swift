import Foundation

@MainActor
extension ClipboardLibraryStore {
    func importPastePinboards(
        _ pinboards: [PastePinboardDescriptor]
    ) async throws -> PastePinboardImportResult {
        guard !isPerformingAction else { throw PastePinboardMigrationError.libraryBusy }
        isPerformingAction = true
        defer { isPerformingAction = false }

        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        var existing = try await repository.collections()
        var importedCount = 0
        var updatedCount = 0
        var skippedCount = 0

        for pinboard in pinboards.sorted(by: { $0.sourceOrder < $1.sourceOrder }) {
            let identifier = pinboard.localCollectionIdentifier
            let normalizedName = pinboard.normalizedName
            if let index = existing.firstIndex(where: { $0.id == identifier }) {
                let duplicate = existing.contains {
                    $0.id != identifier && normalizedImportName($0.name) == normalizedName
                }
                guard !duplicate else {
                    skippedCount += 1
                    continue
                }
                var value = existing[index]
                guard value.name != pinboard.name || value.colorHex != pinboard.colorHex else {
                    skippedCount += 1
                    continue
                }
                value.name = pinboard.name
                value.colorHex = pinboard.colorHex
                try await repository.saveCollection(value)
                existing[index] = value
                updatedCount += 1
            } else if existing.contains(where: { normalizedImportName($0.name) == normalizedName }) {
                skippedCount += 1
            } else {
                let value = ClipboardCollection(
                    id: identifier,
                    name: pinboard.name,
                    colorHex: pinboard.colorHex
                )
                try await repository.saveCollection(value)
                existing.append(value)
                importedCount += 1
            }
        }

        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        reload()
        return PastePinboardImportResult(
            importedCount: importedCount,
            updatedCount: updatedCount,
            skippedCount: skippedCount
        )
    }

    func importPastePinboardContents(
        _ discovery: PastePinboardContentDiscoveryResult,
        pinboards: [PastePinboardDescriptor]
    ) async throws -> ClipboardHistoricalImportResult {
        guard !isPerformingAction else { throw PastePinboardMigrationError.libraryBusy }
        isPerformingAction = true
        defer { isPerformingAction = false }

        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        let collections = try await repository.collections()
        var collectionIDsBySourceIdentifier: [String: String] = [:]
        for pinboard in pinboards {
            guard let sourceIdentifier = pinboard.sourceIdentifier else { continue }
            let collection = collections.first { $0.id == pinboard.localCollectionIdentifier }
                ?? collections.first { normalizedImportName($0.name) == pinboard.normalizedName }
            if let collection {
                collectionIDsBySourceIdentifier[sourceIdentifier] = collection.id
            }
        }

        let entries = discovery.entries.map { entry in
            var value = entry
            value.collectionIDs = Set(entry.sourcePinboardIdentifiers.compactMap {
                collectionIDsBySourceIdentifier[$0]
            })
            return value
        }
        let processor = ClipboardHistoricalImportProcessor(
            repository: repository,
            localDevice: settingsStore.localDevice
        )
        let result = try await processor.importEntries(
            entries,
            settings: settingsStore.settings.clipboard,
            appliesRetention: false
        )
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        reload()
        return result
    }

    private func normalizedImportName(_ value: String) -> String {
        value.folding(
            options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        )
    }
}
