import Foundation

extension WorkspaceAutopilotStore {
    func restoreDisplay(
        _ snapshot: WorkspaceAutopilotUndoSnapshot,
        permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) async throws {
        guard let id = snapshot.displayPresetID, let preset = DisplayPreset.preset(withID: id) else {
            throw WorkspaceAutopilotExecutionError.failed(copy("restore.displayMissing", "Vorheriges Display-Layout fehlt."))
        }
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        let result = await displayStore.applyAwaitingCompletion(preset)
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        guard result.succeeded else { throw WorkspaceAutopilotExecutionError.failed(result.message) }
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        refreshDisplays()
    }

    func restoreInputs(
        _ sourceIDByDeviceID: [String: String],
        activeRouteID: String?,
        permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) async throws {
        let devices = inputSwitchStore.connectedDevices(for: dimmingStore.displays)
        guard !devices.isEmpty,
              devices.allSatisfy({ sourceIDByDeviceID[$0.id] != nil })
        else { throw WorkspaceAutopilotExecutionError.failed(copy("restore.inputsMissing", "Vorherige Monitor-Eingänge fehlen.")) }
        let route = InputRoutingProfile(
            id: "displaypilot-scene-restore",
            name: "DisplayPilot Restore",
            systemImage: "arrow.uturn.backward",
            deviceKind: .custom,
            sourceIDByDeviceID: sourceIDByDeviceID,
            isProtected: true
        )
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        inputSwitchStore.switchAll(to: route, devices: devices)
        try await waitWhile("Eingangs-Wiederherstellung", timeout: 20) { self.inputSwitchStore.isWorking }
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        if let error = inputSwitchStore.lastError { throw WorkspaceAutopilotExecutionError.failed(error) }
        let confirmed = try await confirmedCurrentInputs(
            devices: devices,
            recoveryPermit: permit,
            recoveryOperation: operation
        )
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        guard devices.allSatisfy({ confirmed[$0.id] == sourceIDByDeviceID[$0.id] }) else {
            throw WorkspaceAutopilotExecutionError.failed(
                copy("restore.inputsMismatch", "Mindestens ein Monitor-Eingang wurde nicht wiederhergestellt.")
            )
        }
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        inputSwitchStore.activeRoutingProfileID = activeRouteID
    }

    func restoreScaling(
        _ values: [String: String],
        permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) async throws {
        let targets = mappedDisplays(values)
        guard targets.count == values.count else {
            throw WorkspaceAutopilotExecutionError.failed(
                copy("restore.scalingTargetsMissing", "Nicht alle vorherigen Skalierungsziele sind verbunden.")
            )
        }
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        scalingStore.applyStoredOptions(
            values,
            to: dimmingStore.displays,
            refreshDisplays: { [weak self] in
                guard let self,
                      self.recoveryOperationIsCurrent(permit, operation: operation)
                else { return }
                self.refreshDisplays()
            }
        )
        try await waitWhile("Skalierungs-Wiederherstellung", timeout: 20) {
            self.scalingStore.isWorking
        }
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        if let error = scalingStore.lastError {
            throw WorkspaceAutopilotExecutionError.failed(error)
        }
        guard targets.allSatisfy({ scalingStore.currentOption(for: $0.0)?.id == $0.1 }) else {
            throw WorkspaceAutopilotExecutionError.failed(
                copy(
                    "restore.scalingMismatch",
                    "Mindestens ein Skalierungs- oder Bildratenmodus wurde nicht wiederhergestellt."
                )
            )
        }
    }

    func restorePower(
        _ values: [String: DisplayPowerCommandState],
        permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) async throws {
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        let appliedCount = await inputSwitchStore.setPowerStatesAwaitingCompletion(
            values,
            displays: dimmingStore.displays
        )
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        guard appliedCount > 0 else {
            throw WorkspaceAutopilotExecutionError.failed(copy("restore.powerMissing", "Vorherige Monitor-Stromzustände fehlen."))
        }
        if let error = inputSwitchStore.lastError { throw WorkspaceAutopilotExecutionError.failed(error) }
    }

}
