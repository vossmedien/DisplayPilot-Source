import Foundation

@MainActor
extension ClipboardSyncStore {
    func activateDeviceSyncRuntimeAfterConfigurationChange() {
        if settingsCancellable == nil {
            start()
        } else {
            settingsDidChange(settingsStore.settings.clipboard)
        }
    }

    func validateSyncOperation(
        generation targetGeneration: Int,
        provider: ClipboardSyncProvider
    ) throws {
        try Task.checkCancellation()
        let settings = settingsStore.settings.clipboard
        guard targetGeneration == generation,
              settingsCancellable != nil,
              !isPrivacySuspended,
              settings.hasAcceptedPrivacyDisclosure,
              settings.syncProvider == provider,
              hasOperationalAccess(for: provider)
        else { throw CancellationError() }
        if provider == .displayPilotDevices {
            guard isDeviceGroupConfigured, !deviceSyncRequiresRecoveryConfirmation else {
                throw CancellationError()
            }
        }
    }

    func makeServiceIfNeeded(
        generation targetGeneration: Int,
        provider: ClipboardSyncProvider
    ) async throws -> any ClipboardDeviceSyncing {
        try validateSyncOperation(generation: targetGeneration, provider: provider)
        let pendingCleanup = runtimeCleanupTask
        await pendingCleanup?.value
        try validateSyncOperation(generation: targetGeneration, provider: provider)
        runtimeCleanupTask = nil
        if let service {
            guard activeProvider == provider else { throw CancellationError() }
            return service
        }

        let repository = try repositoryProvider.repository()
        try validateSyncOperation(generation: targetGeneration, provider: provider)
        try await repository.prepare()
        try validateSyncOperation(generation: targetGeneration, provider: provider)

        let nextService: any ClipboardDeviceSyncing
        let nextCrypto: any ClipboardSyncCryptographic
        if usesInjectedServiceFactory || provider == .iCloud {
            try validateSyncOperation(generation: targetGeneration, provider: provider)
            nextService = try await serviceFactory(repository, crypto)
            nextCrypto = crypto
        } else if provider == .displayPilotDevices {
            let advancedEpoch = try await deviceSyncManager.synchronizeKeyEpoch()
            try validateSyncOperation(generation: targetGeneration, provider: provider)
            if advancedEpoch { suspendProtectedVaultRuntime() }
            if advancedEpoch, let state = try await deviceSyncManager.localState() {
                try validateSyncOperation(generation: targetGeneration, provider: provider)
                try await repository.removeSyncScope(state.scope)
                try validateSyncOperation(generation: targetGeneration, provider: provider)
                try await repository.registerSyncScope(
                    state.scope,
                    includesHistory: settingsStore.settings.clipboard.syncsHistory
                )
                try validateSyncOperation(generation: targetGeneration, provider: provider)
            }
            let created = try await deviceSyncManager.makeService(
                repository: repository,
                includesHistory: { @MainActor [weak settingsStore] in
                    settingsStore?.settings.clipboard.syncsHistory ?? false
                }
            )
            nextService = created.0
            nextCrypto = created.1
        } else {
            throw ClipboardSyncProviderSelectionError.disabled
        }

        try validateSyncOperation(generation: targetGeneration, provider: provider)
        service = nextService
        activeCrypto = nextCrypto
        activeProvider = provider
        return nextService
    }
}
