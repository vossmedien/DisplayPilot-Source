import Foundation

protocol ClipboardUserGeneratedContentRecording: Sendable {
    func recordGeneratedContent(_ item: ClipboardItem) async throws -> ClipboardCaptureOutcome
}

protocol ClipboardExistingItemCopyRecording: Sendable {
    func recordCopiedItem(_ item: ClipboardItem) async throws -> ClipboardCaptureOutcome?
}

extension ClipboardCaptureProcessor: ClipboardUserGeneratedContentRecording {
    func recordGeneratedContent(_ item: ClipboardItem) async throws -> ClipboardCaptureOutcome {
        try await prepare()
        return await processUserGenerated(item)
    }
}

/// Resolves current settings and repository availability for every explicit user copy.
/// This keeps generated writes aligned with privacy pauses and session-security locks
/// instead of retaining a repository handle that may have been suspended meanwhile.
actor ClipboardUserGeneratedContentRecorder: ClipboardUserGeneratedContentRecording, ClipboardExistingItemCopyRecording {
    private let settingsSnapshot: @MainActor @Sendable () -> ClipboardSettings
    private let repositorySnapshot: @MainActor @Sendable () throws -> any ClipboardRepositoryAccess
    private let sensitiveVault: any SensitiveClipboardVaultStoring
    private let featureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider

    @MainActor
    init(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        sensitiveVault: any SensitiveClipboardVaultStoring = SensitiveClipboardVaultService.shared,
        featureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.settingsSnapshot = { [weak settingsStore] in
            settingsStore?.settings.clipboard ?? ClipboardSettings()
        }
        self.repositorySnapshot = { [weak repositoryProvider] in
            guard let repositoryProvider else { throw ClipboardDatabaseError.notPrepared }
            return try repositoryProvider.repository()
        }
        self.sensitiveVault = sensitiveVault
        self.featureRuntimeAccessProvider = featureRuntimeAccessProvider
    }

    func recordGeneratedContent(_ item: ClipboardItem) async throws -> ClipboardCaptureOutcome {
        guard try await allowsClipboardHistory() else { return .rejected(.disabled) }
        let settings = await settingsSnapshot().normalized()
        guard try await allowsClipboardHistory() else { return .rejected(.disabled) }
        guard settings.isEnabled, settings.hasAcceptedPrivacyDisclosure else {
            return .rejected(.disabled)
        }
        if settings.pausedUntil.map({ $0 > Date() }) == true {
            return .rejected(.paused)
        }

        // Resolve on every request so session-security suspension remains authoritative.
        let repository = try await repositorySnapshot()
        guard try await allowsClipboardHistory() else { return .rejected(.disabled) }
        let processor = ClipboardCaptureProcessor(
            repository: repository,
            settings: settings,
            sensitiveVault: sensitiveVault,
            featureRuntimeAccessProvider: featureRuntimeAccessProvider,
            liveSettingsSnapshot: settingsSnapshot
        )
        return try await processor.recordGeneratedContent(item)
    }

    func recordCopiedItem(_ item: ClipboardItem) async throws -> ClipboardCaptureOutcome? {
        guard try await allowsClipboardHistory() else { return nil }
        let settings = await settingsSnapshot().normalized()
        guard settings.canAccessHistory,
              settings.pausedUntil.map({ $0 > Date() }) != true
        else { return nil }
        // Resolving the provider also enforces the current session-security lock.
        let repository = try await repositorySnapshot()
        try await repository.prepare()
        guard try await allowsClipboardHistory() else { return nil }
        let currentSettings = await settingsSnapshot().normalized()
        guard currentSettings.canAccessHistory,
              currentSettings.pausedUntil.map({ $0 > Date() }) != true
        else { return nil }
        try Task.checkCancellation()
        if let recordID = ClipboardShelfEntryIdentifier.protectedRecordID(item.id) {
            guard let record = try await sensitiveVault.recordCopy(id: recordID, at: Date()) else { return nil }
            return .protected(record.id)
        }
        guard let result = try await repository.recordCopy(itemID: item.id, at: Date()) else { return nil }
        return .stored(result)
    }

    private func allowsClipboardHistory() async throws -> Bool {
        try Task.checkCancellation()
        let allowed = await featureRuntimeAccessProvider(.clipboardHistory)
        try Task.checkCancellation()
        return allowed
    }
}
