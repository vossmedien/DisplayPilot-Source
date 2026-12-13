import Foundation

extension DisplayHardwareStore {
    func brightnessWriteStatus(for display: DimmableDisplay) -> HardwareControlWriteStatus? {
        if Self.supportsNativeBrightness(for: display) {
            return controlWriteStatusByID[Self.nativeBrightnessControlID(display: display)]
        }

        return controlWriteStatusByID[Self.controlID(.brightness, display: display)]
    }

    func beginControlWriteStatus(
        controlID: String,
        backendTitle: String,
        requestedValue: Double,
        confirmedValue: Double?
    ) {
        controlWriteStatusByID[controlID] = HardwareControlWriteStatus(
            backendTitle: backendTitle,
            requestedValue: min(max(requestedValue, 0), 1),
            initialConfirmedValue: confirmedValue.map { min(max($0, 0), 1) },
            confirmedValue: confirmedValue.map { min(max($0, 0), 1) },
            message: nil,
            error: nil,
            isWorking: true
        )
    }

    func finishControlWriteStatus(controlID: String, confirmedValue: Double, message: String?) {
        let current = controlWriteStatusByID[controlID]
        controlWriteStatusByID[controlID] = HardwareControlWriteStatus(
            backendTitle: current?.backendTitle ?? DisplayCapabilityBackend.unknown.title,
            requestedValue: current?.requestedValue,
            initialConfirmedValue: current?.initialConfirmedValue,
            confirmedValue: min(max(confirmedValue, 0), 1),
            message: message,
            error: nil,
            isWorking: false
        )
    }

    func failControlWriteStatus(controlID: String, confirmedValue: Double?, error: String) {
        let current = controlWriteStatusByID[controlID]
        controlWriteStatusByID[controlID] = HardwareControlWriteStatus(
            backendTitle: current?.backendTitle ?? DisplayCapabilityBackend.unknown.title,
            requestedValue: current?.requestedValue,
            initialConfirmedValue: current?.initialConfirmedValue,
            confirmedValue: confirmedValue.map { min(max($0, 0), 1) },
            message: nil,
            error: error,
            isWorking: false
        )
    }

    func updateControlWriteReadback(controlID: String, confirmedValue: Double) {
        guard let current = controlWriteStatusByID[controlID] else {
            return
        }

        controlWriteStatusByID[controlID] = HardwareControlWriteStatus(
            backendTitle: current.backendTitle,
            requestedValue: current.requestedValue,
            initialConfirmedValue: current.initialConfirmedValue,
            confirmedValue: min(max(confirmedValue, 0), 1),
            message: current.message,
            error: current.error,
            isWorking: current.isWorking
        )
    }

    func removeWriteStatusesForMissingDisplays(activeKeys: Set<String>) {
        controlWriteStatusByID = controlWriteStatusByID.filter { controlID, _ in
            activeKeys.contains { controlID.hasPrefix("\($0)-") }
        }
    }
}
