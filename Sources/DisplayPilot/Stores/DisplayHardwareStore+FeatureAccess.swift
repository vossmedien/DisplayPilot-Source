import Foundation

struct DisplayHardwareDDCRollbackState {
    let displayKey: String
    let controlState: DDCControlState
}

enum DisplayHardwareNativeBrightnessRollbackValue {
    case value(Double)
    case missing
}

@MainActor
extension DisplayHardwareStore {
    func captureDDCRollbackState(
        controlID: String,
        display: DimmableDisplay,
        state: DDCControlState
    ) {
        guard ddcRollbackStateByControlID[controlID] == nil else { return }
        ddcRollbackStateByControlID[controlID] = DisplayHardwareDDCRollbackState(
            displayKey: Self.displayKey(for: display),
            controlState: state
        )
    }

    func restoreDDCRollbackState(controlID: String) {
        guard let rollback = ddcRollbackStateByControlID.removeValue(forKey: controlID) else { return }
        var states = ddcControlStatesByDisplayID[rollback.displayKey] ?? []
        if let index = states.firstIndex(where: { $0.feature == rollback.controlState.feature }) {
            states[index] = rollback.controlState
        } else {
            states.append(rollback.controlState)
        }
        ddcControlStatesByDisplayID[rollback.displayKey] = states
        invalidateCache()
    }

    func captureNativeBrightnessRollbackValue(displayKey: String, previousValue: Double?) {
        guard nativeBrightnessRollbackValueByDisplayID[displayKey] == nil else { return }
        nativeBrightnessRollbackValueByDisplayID[displayKey] = previousValue.map {
            .value($0)
        } ?? .missing
    }

    func restoreNativeBrightnessRollbackValue(displayKey: String) {
        guard let rollback = nativeBrightnessRollbackValueByDisplayID.removeValue(forKey: displayKey) else { return }
        switch rollback {
        case .value(let value):
            nativeBrightnessByDisplayID[displayKey] = value
        case .missing:
            nativeBrightnessByDisplayID.removeValue(forKey: displayKey)
        }
        invalidateCache()
    }

    func restorePendingOptimisticHardwareValues() {
        for controlID in Array(ddcRollbackStateByControlID.keys) {
            restoreDDCRollbackState(controlID: controlID)
        }
        for displayKey in Array(nativeBrightnessRollbackValueByDisplayID.keys) {
            restoreNativeBrightnessRollbackValue(displayKey: displayKey)
        }
    }
}
