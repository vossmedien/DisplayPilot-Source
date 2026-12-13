import Foundation

@MainActor
extension AppDelegate {
    func reconcileInputSwitchRuntime(
        selection: CoreFeatureRuntimeSelection,
        shouldRun: (DisplayPilotFeatureID, Bool) -> Bool
    ) {
        let featureIDs: [DisplayPilotFeatureID] = [
            .displayControl,
            .inputProfiles,
            .displayPower,
            .localNetworkControl
        ]
        let nextAccess = Dictionary(uniqueKeysWithValues: featureIDs.map { id in
            let configured = selection.workspaceDependencyConfiguration[id.rawValue] ?? false
            return (id, shouldRun(id, configured))
        })
        if let inputSwitchRuntimeAccess, inputSwitchRuntimeAccess != nextAccess {
            container.inputSwitchStore.invalidateFeatureRuntimeOperations()
        }
        inputSwitchRuntimeAccess = nextAccess
    }
}
