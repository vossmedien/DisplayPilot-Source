import Foundation

@MainActor
extension ClipboardLibraryStore {
    func preparePasteHistoryPreview(
        _ discovery: PasteHistoryDiscoveryResult
    ) throws -> PasteHistoryDiscoveryResult {
        let policy = ClipboardHistoricalImportPolicy(localDevice: settingsStore.localDevice)
        let filtered = try policy.acceptedEntries(
            from: discovery.entries,
            settings: settingsStore.settings.clipboard
        )
        var result = discovery
        result.entries = filtered.entries
        result.protectedCount += filtered.rejectedCount
        return result
    }

    func importPasteHistory(
        _ discovery: PasteHistoryDiscoveryResult,
        request: PasteHistoryImportRequest
    ) async throws -> ClipboardHistoricalImportResult {
        guard !isPerformingAction else { throw PastePinboardMigrationError.libraryBusy }
        guard discovery.entries.allSatisfy({ request.startDate...request.endDate ~= $0.occurredAt }) else {
            throw PastePinboardMigrationError.invalidDateRange
        }
        isPerformingAction = true
        defer { isPerformingAction = false }

        let repository = try repositoryProvider.repository()
        let processor = ClipboardHistoricalImportProcessor(
            repository: repository,
            localDevice: settingsStore.localDevice
        )
        let result = try await processor.importEntries(
            discovery.entries,
            settings: settingsStore.settings.clipboard
        )
        NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
        reload()
        return result
    }
}
