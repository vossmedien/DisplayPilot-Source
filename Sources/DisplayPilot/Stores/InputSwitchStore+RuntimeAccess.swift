import Foundation

@MainActor
extension InputSwitchStore {
    func invalidateFeatureRuntimeOperations() {
        featureRuntimeGeneration &+= 1
        cancelRuntimeTasks()
        clearRuntimeWorkingState()
    }

    func captureFeatureRuntimeGeneration() -> UInt64 {
        featureRuntimeGeneration
    }

    func requireFeatureRuntimeCurrent(
        _ generation: UInt64,
        requiring featureIDs: [DisplayPilotFeatureID] = []
    ) throws {
        if isSessionSecuritySuspended {
            throw InputSwitchError.sessionSecuritySuspended
        }
        guard generation == featureRuntimeGeneration, !Task.isCancelled else {
            throw CancellationError()
        }
        for featureID in featureIDs {
            switch featureID {
            case .inputProfiles:
                try requireInputProfilesEnabled()
            case .displayPower:
                try requireDisplayPowerEnabled()
            case .localNetworkControl:
                try requireLocalNetworkControlEnabled()
            default:
                guard isCoreFeatureEnabled(featureID) else {
                    throw CancellationError()
                }
            }
        }
    }

    func isFeatureRuntimeCurrent(_ generation: UInt64) -> Bool {
        generation == featureRuntimeGeneration
            && !isSessionSecuritySuspended
            && !Task.isCancelled
    }

    func cancelRuntimeTasks() {
        hardwareActionTask?.cancel()
        discoveryTask?.cancel()
        inputReadTask?.cancel()
        ddcProbeTask?.cancel()
        lgVolumeReadTask?.cancel()
        lgVolumeWriteTask?.cancel()
        hardwareActionTask = nil
        discoveryTask = nil
        inputReadTask = nil
        ddcProbeTask = nil
        lgVolumeReadTask = nil
        lgVolumeWriteTask = nil
        lgVolumeWriteSerial &+= 1
    }

    private func clearRuntimeWorkingState() {
        isWorking = false
        workingSourceID = nil
        isDiscoveringLG = false
        isReadingInputs = false
        isReadingLGVolume = false
        isProbingDDC = false
    }
}
