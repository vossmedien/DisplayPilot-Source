import Combine
import Foundation

@MainActor
extension ClipboardSyncStore {
    func start() {
        CloudKitClipboardSyncService.purgeLeftoverAssetsOnce()
        guard settingsCancellable == nil,
              !isPrivacySuspended,
              hasOperationalAccess() else { return }
        settingsCancellable = settingsStore.$settings
            .map(\.clipboard)
            .removeDuplicates()
            .sink { [weak self] settings in self?.settingsDidChange(settings) }
        libraryCancellable = NotificationCenter.default
            .publisher(for: .displayPilotClipboardLibraryDidChange)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.repositoryDidChange() }
            }
        vaultLockCancellable = NotificationCenter.default
            .publisher(for: .displayPilotProtectedVaultDidLock)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.protectedVaultDidLock() }
            }
        settingsDidChange(settingsStore.settings.clipboard)
        refreshDeviceConfiguration()
    }

    func stop() {
        resumesAfterSessionSecurity = false
        settingsCancellable = nil
        libraryCancellable = nil
        vaultLockCancellable = nil
        suspend(clearState: true)
    }

    func syncNow() {
        guard hasOperationalAccess(), !isPrivacySuspended else { return }
        scheduleSync(delay: .zero)
    }

    func repositoryDidChange() {
        guard state != .disabled, !isPrivacySuspended, hasOperationalAccess() else { return }
        scheduleSync(delay: .milliseconds(450))
    }

    func settingsDidChange(_ settings: ClipboardSettings) {
        guard hasOperationalAccess(using: settings),
              settings.hasAcceptedPrivacyDisclosure,
              !isPrivacySuspended
        else {
            suspend(clearState: true)
            return
        }
        if settings.syncProvider == .displayPilotDevices,
           (!isDeviceGroupConfigured || deviceSyncRequiresRecoveryConfirmation) {
            suspend(clearState: true, clearsSensitiveUI: false)
            return
        }
        if let activeProvider, activeProvider != settings.syncProvider { suspend(clearState: true) }
        if !settings.syncsProtectedVault(for: settings.syncProvider) {
            suspendProtectedVaultRuntime()
        }
        if service == nil { scheduleSync(delay: .zero) }
        if settings.syncsProtectedVault(for: settings.syncProvider), protectedVaultService == nil {
            scheduleSync(delay: .zero)
        }
        startPeriodicSync()
    }

    func scheduleSync(delay: Duration) {
        // Cancelling would abort an upload in flight and, with frequent copies,
        // never let one finish. Run once more afterwards instead.
        if runningSyncGeneration == generation {
            followUpSyncDelay = min(delay, followUpSyncDelay ?? delay)
            return
        }
        followUpSyncDelay = nil
        generation += 1
        let targetGeneration = generation
        let priorSync = syncTask
        priorSync?.cancel()
        syncTask = Task { @MainActor [weak self] in
            defer { self?.syncTaskDidFinish(generation: targetGeneration) }
            await priorSync?.value
            do { try await Task.sleep(for: delay) } catch { return }
            guard !Task.isCancelled else { return }
            self?.runningSyncGeneration = targetGeneration
            await self?.runSync(generation: targetGeneration)
        }
    }

    private func syncTaskDidFinish(generation targetGeneration: Int) {
        guard targetGeneration == generation else { return }
        syncTask = nil
        runningSyncGeneration = nil
        if let delay = followUpSyncDelay { scheduleSync(delay: delay) }
    }

    func runSync(generation: Int) async {
        let provider = settingsStore.settings.clipboard.syncProvider
        do {
            try validateSyncOperation(generation: generation, provider: provider)
            if provider == .displayPilotDevices, service != nil,
               try await deviceSyncManager.synchronizeKeyEpoch() {
                try validateSyncOperation(generation: generation, provider: provider)
                if let state = try await deviceSyncManager.localState() {
                    try await reseedDeviceScope(state.scope)
                }
                suspend(clearState: false)
                state = .preparing
                protectedVaultState = .preparing
                scheduleSync(delay: .zero)
                return
            }
            state = service == nil ? .preparing : .syncing
            errorMessage = nil
            let service = try await makeServiceIfNeeded(
                generation: generation,
                provider: provider
            )
            try validateSyncOperation(generation: generation, provider: provider)
            try await service.prepare()
            try validateSyncOperation(generation: generation, provider: provider)
            state = .syncing
            try await syncLibraryChangesResolvingCloudConflict(
                using: service, generation: generation, provider: provider
            )
            try validateSyncOperation(generation: generation, provider: provider)
            let crypto = activeCrypto
            let fingerprint = try await crypto.keyFingerprint()
            try validateSyncOperation(generation: generation, provider: provider)
            keyFingerprint = fingerprint
            let knownDevices = await service.knownDevices()
            try validateSyncOperation(generation: generation, provider: provider)
            devices = knownDevices
            if provider == .displayPilotDevices {
                await refreshDeviceMembersDuringSync(generation: generation)
            }
            try validateSyncOperation(generation: generation, provider: provider)
            lastSyncedAt = Date()
            state = .upToDate
            onRemoteChanges?()
            await runProtectedVaultSync(generation: generation, provider: provider)
        } catch {
            guard (try? validateSyncOperation(generation: generation, provider: provider)) != nil else {
                return
            }
            if provider == .displayPilotDevices,
               let deviceError = error as? DeviceSyncError,
               deviceError == .keyEpochUnavailable {
                suspend(clearState: false)
                startPeriodicSync()
            }
            state = .failed
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            if settingsStore.settings.clipboard.syncsProtectedVault(for: provider) {
                protectedVaultState = .failed
                protectedVaultError = errorMessage
            }
        }
    }

    func startPeriodicSync() {
        guard periodicTask == nil, hasOperationalAccess() else { return }
        periodicTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard !Task.isCancelled else { return }
                self?.syncNow()
            }
        }
    }

    func suspend(clearState: Bool, clearsSensitiveUI: Bool? = nil) {
        generation += 1
        if clearsSensitiveUI ?? clearState {
            cancelSensitiveUIOperations(clearPublishedState: true)
        }
        syncTask?.cancel()
        periodicTask?.cancel()
        let currentSync = syncTask
        syncTask = nil
        periodicTask = nil
        let current = service
        let currentProtectedVault = protectedVaultService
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
        let cleanup = Task { [crypto] in
            await current?.suspend()
            await currentProtectedVault?.suspend()
            await priorCleanup?.value
            await currentSync?.value
            for operation in runtimeOperations {
                _ = await operation.result
            }
            await clearDistinctClipboardSyncCryptoCaches(currentCrypto, crypto)
        }
        runtimeCleanupGeneration &+= 1
        runtimeCleanupTask = cleanup
        if clearState {
            state = .disabled
            protectedVaultState = .disabled
            protectedVaultError = nil
            errorMessage = nil
            keyFingerprint = nil
            devices = []
            deviceMembers = []
            lastDevicePublicationAt = nil
        }
    }

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }

}

func clearDistinctClipboardSyncCryptoCaches(
    _ primary: any ClipboardSyncCryptographic,
    _ fallback: any ClipboardSyncCryptographic
) async {
    await primary.clearCachedKey()
    if primary !== fallback {
        await fallback.clearCachedKey()
    }
}
