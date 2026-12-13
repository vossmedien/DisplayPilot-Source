import Foundation

@MainActor
extension ClipboardSyncStore {
    func beginSessionSecuritySuspension() {
        deviceSyncManager.invalidatePendingSensitiveOperations()
        sessionSecurityGeneration &+= 1
        guard !isPrivacySuspended else { return }
        resumesAfterSessionSecurity = settingsCancellable != nil
        sessionSecurityCleanupStarted = true
        sessionSecurityPurgeStarted = false
        isPrivacySuspended = true
        cancelSensitiveUIOperations(clearPublishedState: true)
        generation += 1
        syncTask?.cancel()
        periodicTask?.cancel()
        let currentSync = syncTask
        syncTask = nil
        periodicTask = nil
        let currentService = service
        let currentProtectedVaultService = protectedVaultService
        let currentCrypto = activeCrypto
        let priorCleanup = runtimeCleanupTask
        let runtimeOperations = Array(runtimeOperationTasks.values)
        runtimeOperations.forEach { $0.cancel() }
        runtimeOperationTasks.removeAll()
        service = nil
        protectedVaultService = nil
        activeProtectedVaultProvider = nil
        activeProvider = nil
        activeCrypto = crypto
        let cleanup = Task { [crypto, repositoryProvider] in
            await currentService?.suspend()
            await currentProtectedVaultService?.suspend()
            await priorCleanup?.value
            await currentSync?.value
            for operation in runtimeOperations {
                _ = await operation.result
            }
            await clearDistinctClipboardSyncCryptoCaches(currentCrypto, crypto)
            await repositoryProvider.clearSensitiveCache()
        }
        sessionSecurityCleanupTask = cleanup
        runtimeCleanupGeneration &+= 1
        runtimeCleanupTask = cleanup
        state = .disabled
        protectedVaultState = .disabled
        protectedVaultError = nil
        errorMessage = nil
        keyFingerprint = nil
        devices.removeAll(keepingCapacity: false)
        deviceMembers.removeAll(keepingCapacity: false)
        pairingInvitation = nil
        incomingPairing = nil
        joinPreview = nil
        pendingDeviceRecoveryCode = nil
        lastDevicePublicationAt = nil
    }

    func suspendForSessionSecurity() async {
        if !isPrivacySuspended { beginSessionSecuritySuspension() }
        await sessionSecurityCleanupTask?.value
        await awaitStableRuntimeCleanup()
    }

    func purgeForSessionSecurity() async {
        await suspendForSessionSecurity()
        guard !sessionSecurityPurgeStarted else { return }
        sessionSecurityPurgeStarted = true
    }

    func resumeAfterSessionSecurity(allowingRuntime: Bool = true) async {
        let targetGeneration = sessionSecurityGeneration
        await resumeFromSessionSecurity(
            allowingRuntime: allowingRuntime,
            generation: targetGeneration
        )
    }

    func suspendForPrivacy() {
        beginSessionSecuritySuspension()
        Task { @MainActor [weak self] in await self?.suspendForSessionSecurity() }
    }

    @discardableResult
    func resumeAfterPrivacy() -> Task<Void, Never> {
        let targetGeneration = sessionSecurityGeneration
        return Task { @MainActor [weak self] in
            guard let self else { return }
            await resumeFromSessionSecurity(
                allowingRuntime: true,
                generation: targetGeneration
            )
        }
    }

    private func resumeFromSessionSecurity(
        allowingRuntime: Bool,
        generation targetGeneration: Int
    ) async {
        await sessionSecurityCleanupTask?.value
        await awaitStableRuntimeCleanup()
        guard !Task.isCancelled,
              targetGeneration == sessionSecurityGeneration,
              isPrivacySuspended else { return }
        let shouldResume = resumesAfterSessionSecurity && allowingRuntime
        resumesAfterSessionSecurity = false
        isPrivacySuspended = false
        sessionSecurityCleanupStarted = false
        sessionSecurityPurgeStarted = false
        sessionSecurityCleanupTask = nil
        runtimeCleanupTask = nil
        if shouldResume {
            settingsDidChange(settingsStore.settings.clipboard)
            refreshDeviceConfiguration()
        }
    }

    private func awaitStableRuntimeCleanup() async {
        while true {
            let cleanupGeneration = runtimeCleanupGeneration
            let cleanup = runtimeCleanupTask
            await cleanup?.value
            guard cleanupGeneration != runtimeCleanupGeneration else { return }
        }
    }
}
