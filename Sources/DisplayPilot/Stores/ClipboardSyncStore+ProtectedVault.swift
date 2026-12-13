import Foundation

@MainActor
extension ClipboardSyncStore {
    func protectedVaultDidLock() {
        guard protectedVaultService != nil,
              !isPrivacySuspended,
              settingsStore.settings.clipboard.syncsProtectedVault(
                for: settingsStore.settings.clipboard.syncProvider
              ) else { return }
        syncTask?.cancel()
        scheduleSync(delay: .milliseconds(450))
    }

    func enableProtectedVaultSync() async {
        let provider = settingsStore.settings.clipboard.syncProvider
        guard provider.isEnabled,
              hasOperationalAccess(for: provider),
              !isPrivacySuspended,
              settingsStore.settings.clipboard.hasAcceptedPrivacyDisclosure,
              let sensitiveVault else {
            protectedVaultState = .failed
            protectedVaultError = ClipboardSyncProviderSelectionError.disabled.localizedDescription
            return
        }
        if settingsStore.settings.clipboard.syncsProtectedVault(for: provider) { return }
        protectedVaultState = .preparing
        protectedVaultError = nil
        do {
            _ = try await sensitiveVault.records(reason: L10n.string(
                "clipboard.vault.sync.auth",
                "Geschützten Tresor für die Synchronisierung freigeben"
            ))
            try validateProtectedVaultProvider(provider)
            let candidate = try await makeProtectedVaultService(for: provider)
            try validateProtectedVaultProvider(provider)
            try await candidate.seedAuthenticatedLocalRecords()
            try validateProtectedVaultProvider(provider)
            protectedVaultService = candidate
            activeProtectedVaultProvider = provider
            settingsStore.updateClipboardSettings { settings in
                switch provider {
                case .disabled: break
                case .iCloud: settings.syncsProtectedVaultToICloud = true
                case .displayPilotDevices: settings.syncsProtectedVaultToDevices = true
                }
            }
            syncNow()
        } catch {
            protectedVaultState = .failed
            protectedVaultError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }

    func disableProtectedVaultSync() {
        let provider = settingsStore.settings.clipboard.syncProvider
        settingsStore.updateClipboardSettings { settings in
            switch provider {
            case .disabled: break
            case .iCloud: settings.syncsProtectedVaultToICloud = false
            case .displayPilotDevices: settings.syncsProtectedVaultToDevices = false
            }
        }
        suspendProtectedVaultRuntime()
    }

    func suspendProtectedVaultRuntime() {
        guard let protectedVaultService else {
            protectedVaultState = .disabled
            protectedVaultError = nil
            return
        }
        generation += 1
        let interruptedSync = syncTask
        interruptedSync?.cancel()
        syncTask = nil
        self.protectedVaultService = nil
        activeProtectedVaultProvider = nil
        protectedVaultState = .disabled
        protectedVaultError = nil
        Task { [weak self] in
            await protectedVaultService.suspend()
            await interruptedSync?.value
            guard let self, !isPrivacySuspended, hasOperationalAccess() else { return }
            scheduleSync(delay: .zero)
        }
    }

    func runProtectedVaultSync(generation: Int, provider: ClipboardSyncProvider) async {
        guard settingsStore.settings.clipboard.syncsProtectedVault(for: provider) else { return }
        do {
            try validateProtectedVaultSyncOperation(generation: generation, provider: provider)
            protectedVaultState = .syncing
            protectedVaultError = nil
            let service: ProtectedVaultSyncService
            if let current = protectedVaultService, activeProtectedVaultProvider == provider {
                service = current
            } else {
                service = try await makeProtectedVaultService(for: provider)
                try validateProtectedVaultSyncOperation(generation: generation, provider: provider)
                protectedVaultService = service
                activeProtectedVaultProvider = provider
            }
            let result: (awaitsUnlock: Bool, appliedRemote: Bool)
            do {
                result = try await service.sync()
            } catch ClipboardCloudSyncError.serverRecordChanged where provider == .iCloud {
                result = try await service.sync()
            }
            try validateProtectedVaultSyncOperation(generation: generation, provider: provider)
            protectedVaultState = result.awaitsUnlock ? .waitingForUnlock : .upToDate
            if result.appliedRemote {
                NotificationCenter.default.post(name: .displayPilotClipboardLibraryDidChange, object: nil)
            }
        } catch {
            guard (try? validateProtectedVaultSyncOperation(
                generation: generation, provider: provider
            )) != nil else { return }
            if error is ProtectedVaultSyncApplyError {
                protectedVaultState = .waitingForUnlock
                protectedVaultError = nil
            } else {
                protectedVaultState = .failed
                protectedVaultError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

    private func validateProtectedVaultProvider(_ provider: ClipboardSyncProvider) throws {
        try Task.checkCancellation()
        guard settingsStore.settings.clipboard.syncProvider == provider,
              hasOperationalAccess(for: provider),
              !isPrivacySuspended else { throw CancellationError() }
    }

    private func validateProtectedVaultSyncOperation(
        generation: Int,
        provider: ClipboardSyncProvider
    ) throws {
        try validateSyncOperation(generation: generation, provider: provider)
        guard settingsStore.settings.clipboard.syncsProtectedVault(for: provider) else {
            throw CancellationError()
        }
    }

    private func makeProtectedVaultService(for provider: ClipboardSyncProvider) async throws -> ProtectedVaultSyncService {
        guard let sensitiveVault else { throw SensitiveClipboardVaultError.authenticationUnavailable }
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        let transport: any ClipboardSyncTransport
        let vaultCrypto: any ClipboardSyncCryptographic
        let localDeviceIdentifier: String
        let keyEpoch: Int
        switch provider {
        case .disabled:
            throw ClipboardSyncProviderSelectionError.disabled
        case .iCloud:
            guard cloudEntitlementChecker(cloudContainerIdentifier) else {
                throw ClipboardCloudSyncError.missingEntitlement
            }
            let scope = ClipboardSyncScope.iCloudPrivateVault
            transport = CloudKitClipboardSyncService(
                containerIdentifier: cloudContainerIdentifier,
                zoneName: CloudKitClipboardSyncService.protectedVaultZoneName,
                scope: scope,
                stateReader: { try await repository.syncMetadata(scope: scope, for: "cloudKitSyncEngineState") },
                stateWriter: { try await repository.setSyncMetadata($0, scope: scope, for: "cloudKitSyncEngineState") }
            )
            vaultCrypto = crypto
            localDeviceIdentifier = settingsStore.localDevice.identifier
            keyEpoch = 1
        case .displayPilotDevices:
            guard isDeviceGroupConfigured, !deviceSyncRequiresRecoveryConfirmation else {
                throw ClipboardSyncProviderSelectionError.deviceGroupMissing
            }
            (transport, vaultCrypto, localDeviceIdentifier, keyEpoch) = try await deviceSyncManager
                .makeProtectedVaultTransport(repository: repository)
        }
        _ = try await vaultCrypto.keyFingerprint()
        return ProtectedVaultSyncService(
            repository: repository,
            vault: sensitiveVault,
            crypto: vaultCrypto,
            transport: transport,
            localDeviceIdentifier: localDeviceIdentifier,
            keyEpoch: keyEpoch
        )
    }
}
