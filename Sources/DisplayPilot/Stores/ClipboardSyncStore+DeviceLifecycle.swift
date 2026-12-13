import Foundation

@MainActor
extension ClipboardSyncStore {
    func removeLocalDeviceScope(_ scope: ClipboardSyncScope) async throws {
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        try await repository.removeSyncScope(scope)
        try await repository.removeSyncScope(
            .displayPilotVault(groupIdentifier: scope.identifier)
        )
    }

    func reseedDeviceScope(_ scope: ClipboardSyncScope) async throws {
        let repository = try repositoryProvider.repository()
        try await repository.prepare()
        try await repository.removeSyncScope(scope)
        try await repository.registerSyncScope(
            scope,
            includesHistory: settingsStore.settings.clipboard.syncsHistory
        )
    }

    func finishLeavingDeviceGroup() {
        suspend(clearState: true)
        isDeviceGroupConfigured = false
        deviceMembers = []
        pairingInvitation = nil
        incomingPairing = nil
        joinPreview = nil
        deviceSyncRequiresRecoveryConfirmation = false
        pendingDeviceRecoveryCode = nil
        settingsStore.updateClipboardSettings {
            $0.syncProvider = .disabled
            $0.syncsProtectedVaultToDevices = false
        }
    }

    func resetServiceForDeviceKeyRotation() {
        suspend(clearState: false)
        if !isPrivacySuspended, hasOperationalAccess(for: .displayPilotDevices) {
            state = .preparing
        }
    }

    func error(for availability: DeviceSyncAvailability) -> DeviceSyncError {
        switch availability {
        case .relayNotConfigured: .relayNotConfigured
        case .invalidEndpoint: .invalidEndpoint
        case .trialOrLicenseRequired: .trialOrLicenseRequired
        case .licenseExpiredOrRevoked: .licenseExpiredOrRevoked
        case .serverMaintenance: .serverMaintenance
        case .incompatibleResponse: .incompatibleResponse
        default: .relayUnavailable
        }
    }
}
