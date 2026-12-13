import Foundation

struct FeatureToolboxProductGate: Equatable {
    let allowsApplicationRuntime: Bool
    let allowsProductActions: Bool
    let accessState: DisplayPilotFeatureAccessState

    var allowsMutations: Bool {
        allowsApplicationRuntime && allowsProductActions && accessState.isAllowed
    }

    func runtimeState(
        whenAllowed state: @autoclosure () -> DisplayPilotFeatureRuntimeDisplayState
    ) -> DisplayPilotFeatureRuntimeDisplayState {
        allowsMutations ? state() : .blocked
    }
}
