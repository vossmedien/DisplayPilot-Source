import Foundation

extension DisplayHardwareStore {
    func replaceControlState(_ state: DDCControlState, for display: DimmableDisplay) {
        let displayKey = Self.displayKey(for: display)
        var states = ddcControlStatesByDisplayID[displayKey] ?? []
        if let index = states.firstIndex(where: { $0.feature == state.feature }) {
            states[index] = state
        } else {
            states.append(state)
        }
        ddcControlStatesByDisplayID[displayKey] = states
        invalidateCache()
    }

    func abandonDDCControlRequest(controlID: String, requestID: UInt64) {
        guard ddcControlRequestIDByID[controlID] == requestID else { return }
        restoreDDCRollbackState(controlID: controlID)
        controlWriteStatusByID.removeValue(forKey: controlID)
        completeDDCControlRequest(controlID: controlID)
    }

    func cancelDDCControlWritesForMissingDisplays(activeKeys: Set<String>) {
        let missingControlIDs = ddcControlWriteTasksByID.keys.filter { controlID in
            !activeKeys.contains(where: { controlID.hasPrefix("\($0)-") })
        }

        for controlID in missingControlIDs {
            ddcControlWriteTasksByID[controlID]?.cancel()
            completeDDCControlRequest(controlID: controlID)
        }

        let missingReadbackIDs = ddcControlReadbackTasksByID.keys.filter { controlID in
            !activeKeys.contains(where: { controlID.hasPrefix("\($0)-") })
        }

        for controlID in missingReadbackIDs {
            cancelDDCControlReadback(controlID: controlID)
        }
    }
}
