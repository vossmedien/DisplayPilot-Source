import Foundation

@MainActor
extension ClipboardSyncStore {
    func refreshDeviceSyncAvailability() async {
        await performSensitiveDeviceUIOperation(
            supersedesDeviceConfiguration: false
        ) { [weak self] epoch in
            guard let self else { throw CancellationError() }
            try await loadDeviceSyncAvailability(epoch: epoch)
        }
    }

    func createDeviceSyncGroup() async {
        await performSensitiveDeviceUIOperation { [weak self] epoch in
            guard let self else { throw CancellationError() }
            try await loadDeviceSyncAvailability(epoch: epoch)
            guard deviceSyncAvailability.allowsGroupCreation else {
                throw error(for: deviceSyncAvailability)
            }
            _ = try await deviceSyncManager.createGroup(
                alias: settingsStore.localDevice.name,
                appVersion: appVersion
            )
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            let recoveryCode = try await deviceSyncManager.recoveryCode()
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            isDeviceGroupConfigured = true
            deviceSyncRequiresRecoveryConfirmation = true
            pendingDeviceRecoveryCode = recoveryCode
        }
    }

    func confirmDeviceSyncRecoverySaved() async {
        await performSensitiveDeviceUIOperation { [weak self] epoch in
            guard let self else { throw CancellationError() }
            try await deviceSyncManager.confirmActivation()
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            deviceSyncRequiresRecoveryConfirmation = false
            pendingDeviceRecoveryCode = nil
            isDeviceGroupConfigured = true
            settingsStore.updateClipboardSettings { $0.syncProvider = .displayPilotDevices }
            activateDeviceSyncRuntimeAfterConfigurationChange()
            syncNow()
        }
    }

    func startDevicePairing() async {
        await performSensitiveDeviceUIOperation { [weak self] epoch in
            guard let self else { throw CancellationError() }
            let invitation = try await deviceSyncManager.startPairing()
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            pairingInvitation = invitation
            incomingPairing = nil
        }
    }

    func checkIncomingPairing() async {
        await performSensitiveDeviceUIOperation { [weak self] epoch in
            guard let self else { throw CancellationError() }
            let incoming = try await deviceSyncManager.incomingPairing()
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            incomingPairing = incoming
        }
    }

    func approveIncomingPairing() async {
        await performSensitiveDeviceUIOperation { [weak self] epoch in
            guard let self else { throw CancellationError() }
            guard let incomingPairing else { throw DeviceSyncError.pairingNotApproved }
            try await deviceSyncManager.approvePairing(incomingPairing)
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            self.incomingPairing = nil
            pairingInvitation = nil
            try await loadDeviceMembers(epoch: epoch)
        }
    }

    func requestDevicePairing(code: String) async {
        await performSensitiveDeviceUIOperation { [weak self] epoch in
            guard let self else { throw CancellationError() }
            let preview = try await deviceSyncManager.requestJoin(
                code: code,
                alias: settingsStore.localDevice.name,
                appVersion: appVersion
            )
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            joinPreview = preview
        }
    }

    func completeDevicePairing() async {
        await performSensitiveDeviceUIOperation { [weak self] epoch in
            guard let self else { throw CancellationError() }
            guard try await deviceSyncManager.completePendingJoin() != nil else {
                throw DeviceSyncError.pairingNotApproved
            }
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            try await deviceSyncManager.confirmActivation()
            try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
            isDeviceGroupConfigured = true
            deviceSyncRequiresRecoveryConfirmation = false
            joinPreview = nil
            settingsStore.updateClipboardSettings { $0.syncProvider = .displayPilotDevices }
            activateDeviceSyncRuntimeAfterConfigurationChange()
            syncNow()
        }
    }

    func refreshDeviceMembers() async {
        guard isDeviceGroupConfigured else {
            deviceMembers = []
            return
        }
        await performSensitiveDeviceUIOperation(
            supersedesDeviceConfiguration: false
        ) { [weak self] epoch in
            guard let self else { throw CancellationError() }
            try await loadDeviceMembers(epoch: epoch)
        }
    }

    func loadDeviceSyncAvailability(epoch: Int) async throws {
        deviceSyncAvailability = .checking
        let availability = await deviceSyncManager.availability()
        try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
        deviceSyncAvailability = availability
    }

    func loadDeviceMembers(epoch: Int) async throws {
        let members = try await deviceSyncManager.members()
        try validateSensitiveUIOperation(epoch, provider: .displayPilotDevices)
        deviceMembers = members
    }

    func renameLocalDevice(_ alias: String) async {
        await performDeviceOperation {
            try await deviceSyncManager.renameLocalDevice(alias)
            await refreshDeviceMembers()
        }
    }

    func revokeDevice(_ member: DeviceSyncVisibleMember) async {
        await performDeviceOperation {
            let state = try await deviceSyncManager.revokeDevice(member.id)
            // The relay already rotated its key epoch. Complete the matching local
            // scope reset even if module availability changes during that request.
            try await reseedDeviceScope(state.scope)
            resetServiceForDeviceKeyRotation()
            await refreshDeviceMembers()
            syncNow()
        }
    }

    // Leave/delete mutate the relay and therefore require operational module access.
    // After relay success, local scope cleanup intentionally finishes without a
    // second gate so this Mac cannot retain stale credentials or provider state.
    func leaveDeviceGroup() async {
        await performDeviceOperation {
            let scope = try await deviceSyncManager.leaveGroup()
            try await removeLocalDeviceScope(scope)
            finishLeavingDeviceGroup()
        }
    }

    func deleteDeviceGroup() async {
        await performDeviceOperation {
            let scope = try await deviceSyncManager.deleteGroup()
            try await removeLocalDeviceScope(scope)
            finishLeavingDeviceGroup()
        }
    }

    func performDeviceOperation(_ operation: () async throws -> Void) async {
        errorMessage = nil
        do {
            // Gate immediately before entering the remote transaction. Once a
            // relay mutation succeeds, its closure may finish the matching local
            // credential/scope cleanup even if availability changes mid-flight.
            try requireOperationalAccess(for: .displayPilotDevices)
            try await operation()
        } catch {
            guard !Task.isCancelled,
                  !isPrivacySuspended,
                  hasOperationalAccess(for: .displayPilotDevices)
            else { return }
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }
}
