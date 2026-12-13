import Foundation

extension DisplayHardwareStore {
    func finishNativeBrightnessRequest(
        displayKey: String,
        requestID: UInt64,
        controlID: String,
        displayName: String,
        requestedValue: Double,
        confirmedValue: Double,
        recoveryPermit: WorkspaceFeatureRecoveryPermit?
    ) {
        guard nativeBrightnessRequestIDByDisplayID[displayKey] == requestID else {
            return
        }

        guard hasDisplayControlAccess(using: recoveryPermit) else {
            abandonNativeBrightnessRequest(
                displayKey: displayKey,
                requestID: requestID,
                controlID: controlID
            )
            return
        }

        nativeBrightnessByDisplayID[displayKey] = min(max(confirmedValue, 0), 1)
        completeNativeBrightnessRequest(displayKey: displayKey, controlID: controlID)
        lastMessage = nativeBrightnessMessage(
            displayName: displayName,
            requestedValue: requestedValue,
            confirmedValue: confirmedValue
        )
        finishControlWriteStatus(controlID: controlID, confirmedValue: confirmedValue, message: lastMessage)
        DiagnosticsEventStore.shared.recordInfo(source: "Hardware", message: lastMessage)
    }

    func failNativeBrightnessRequest(
        displayKey: String,
        requestID: UInt64,
        controlID: String,
        actualValue: Double?,
        error: Error,
        recoveryPermit: WorkspaceFeatureRecoveryPermit?
    ) {
        guard nativeBrightnessRequestIDByDisplayID[displayKey] == requestID else {
            return
        }

        guard hasDisplayControlAccess(using: recoveryPermit) else {
            abandonNativeBrightnessRequest(
                displayKey: displayKey,
                requestID: requestID,
                controlID: controlID
            )
            return
        }

        if let actualValue {
            nativeBrightnessByDisplayID[displayKey] = min(max(actualValue, 0), 1)
        } else {
            nativeBrightnessByDisplayID.removeValue(forKey: displayKey)
        }
        completeNativeBrightnessRequest(displayKey: displayKey, controlID: controlID)
        lastError = error.localizedDescription
        failControlWriteStatus(controlID: controlID, confirmedValue: actualValue, error: error.localizedDescription)
        DiagnosticsEventStore.shared.recordError(source: "Hardware", message: lastError)
    }

    private func completeNativeBrightnessRequest(displayKey: String, controlID: String) {
        nativeBrightnessWriteTasksByDisplayID[displayKey] = nil
        nativeBrightnessRequestIDByDisplayID[displayKey] = nil
        nativeBrightnessRollbackValueByDisplayID.removeValue(forKey: displayKey)
        if workingControlID == controlID {
            workingControlID = nil
        }
    }

    func abandonNativeBrightnessRequest(
        displayKey: String,
        requestID: UInt64,
        controlID: String
    ) {
        guard nativeBrightnessRequestIDByDisplayID[displayKey] == requestID else { return }
        restoreNativeBrightnessRollbackValue(displayKey: displayKey)
        controlWriteStatusByID.removeValue(forKey: controlID)
        completeNativeBrightnessRequest(displayKey: displayKey, controlID: controlID)
    }
}
