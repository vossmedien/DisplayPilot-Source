import Foundation

@MainActor
extension ClipboardSyncStore {
    func refreshDeviceConfiguration() {
        deviceConfigurationRefreshGeneration += 1
        let targetGeneration = deviceConfigurationRefreshGeneration
        deviceConfigurationTask?.cancel()
        deviceConfigurationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if targetGeneration == deviceConfigurationRefreshGeneration {
                    deviceConfigurationTask = nil
                }
            }
            guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
            deviceSyncAvailability = .checking
            let availability = await deviceSyncManager.availability()
            guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
            deviceSyncAvailability = availability
            do {
                let isConfigured = try await deviceSyncManager.localState() != nil
                guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
                let activationConfirmed: Bool
                let recoveryCode: String?
                if isConfigured {
                    let wasActive = settingsStore.settings.clipboard.syncProvider == .displayPilotDevices
                    activationConfirmed = try await deviceSyncManager.isActivationConfirmed(
                        assumeLegacyActive: wasActive
                    )
                    guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
                    if activationConfirmed {
                        recoveryCode = nil
                    } else {
                        recoveryCode = try await deviceSyncManager.recoveryCode()
                        guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
                    }
                } else {
                    activationConfirmed = false
                    recoveryCode = nil
                }
                guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
                isDeviceGroupConfigured = isConfigured
                deviceSyncRequiresRecoveryConfirmation = isConfigured && !activationConfirmed
                pendingDeviceRecoveryCode = recoveryCode

                let currentSettings = settingsStore.settings.clipboard
                if currentSettings.syncProvider == .displayPilotDevices {
                    settingsDidChange(currentSettings)
                }
                if activationConfirmed {
                    do {
                        let members = try await deviceSyncManager.members()
                        guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
                        deviceMembers = members
                    } catch {
                        guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
                        deviceMembers = []
                        errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                    }
                }
            } catch {
                guard isCurrentDeviceConfigurationRefresh(targetGeneration) else { return }
                isDeviceGroupConfigured = false
                deviceSyncRequiresRecoveryConfirmation = false
                pendingDeviceRecoveryCode = nil
                errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        }
    }

    private func isCurrentDeviceConfigurationRefresh(_ targetGeneration: Int) -> Bool {
        targetGeneration == deviceConfigurationRefreshGeneration
            && !Task.isCancelled
            && settingsCancellable != nil
            && !isPrivacySuspended
            && hasOperationalAccess(for: .displayPilotDevices)
    }
}
