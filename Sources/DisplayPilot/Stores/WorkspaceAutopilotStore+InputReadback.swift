import Foundation

extension WorkspaceAutopilotStore {
    func confirmedCurrentInputs(
        devices: [DisplayInputDevice],
        recoveryPermit: WorkspaceFeatureRecoveryPermit? = nil,
        recoveryOperation: WorkspaceAutopilotOperation? = nil
    ) async throws -> [String: String] {
        guard !devices.isEmpty else {
            throw WorkspaceAutopilotExecutionError.failed(
                copy("verify.inputNoDisplay", "Kein verbundener Monitor kann gelesen werden.")
            )
        }
        if let recoveryPermit, let recoveryOperation {
            try requireRecoveryOperationIsCurrent(
                recoveryPermit,
                operation: recoveryOperation
            )
        }
        for device in devices {
            inputSwitchStore.currentSourceIDByDeviceID.removeValue(forKey: device.id)
        }
        if let recoveryPermit, let recoveryOperation {
            try requireRecoveryOperationIsCurrent(
                recoveryPermit,
                operation: recoveryOperation
            )
        }
        inputSwitchStore.refreshCurrentInputs(devices: devices)
        guard inputSwitchStore.isReadingInputs else {
            throw WorkspaceAutopilotExecutionError.failed(
                inputSwitchStore.lastError ?? copy("verify.inputReadNotStarted", "Die Eingangskontrolle konnte nicht gestartet werden.")
            )
        }
        try await waitWhile("Monitor-Eingangskontrolle", timeout: 20) {
            self.inputSwitchStore.isReadingInputs
        }
        if let recoveryPermit, let recoveryOperation {
            try requireRecoveryOperationIsCurrent(
                recoveryPermit,
                operation: recoveryOperation
            )
        }
        let confirmed = inputSwitchStore.currentSourceIDByDeviceID.filter { entry in
            devices.contains { $0.id == entry.key }
        }
        guard confirmed.count == devices.count else {
            throw WorkspaceAutopilotExecutionError.failed(
                inputSwitchStore.lastError ?? copy("verify.inputReadIncomplete", "Nicht alle Monitor-Eingänge konnten gelesen werden.")
            )
        }
        return confirmed
    }
}
