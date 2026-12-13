import Foundation

extension WorkspaceAutopilotOperation {
    var requiredFeatureIDs: Set<DisplayPilotFeatureID> {
        var result: Set<DisplayPilotFeatureID> = [.workspaceAutopilot]
        switch self {
        case .displayPreset, .brightness:
            result.insert(.displayControl)
        case .inputRoute:
            result.insert(.inputProfiles)
        case .scaling:
            result.insert(.extendedResolutions)
        case .power:
            result.insert(.displayPower)
        case .windowLayout:
            result.insert(.windowLayouts)
        case .windowSwitcher:
            result.insert(.windowSwitcher)
        case .menuBar:
            result.insert(.menuBarControl)
        case .clipboardRules:
            result.insert(.clipboardHistory)
        case .presentation:
            result.insert(.privacyGuard)
        case .alwaysAwake:
            result.insert(.alwaysAwake)
        case .automationRules:
            result.insert(.automation)
        case .appVolumes:
            result.insert(.appVolume)
        case .launch, .appAction, .audioOutput, .focusShortcut:
            break
        }
        return result
    }
    var requiredMutationFeatureIDs: Set<DisplayPilotFeatureID> { [] }
}
enum WorkspaceFeatureAccessPolicy {
    @MainActor
    static func applyingRuntimeAccess(
        to plan: WorkspaceAutopilotPlan,
        featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider,
        featureMutationAccessProvider: DisplayPilotFeatureRuntimeAccessProvider? = nil
    ) -> WorkspaceAutopilotPlan {
        var result = plan
        result.steps = plan.steps.map { step in
            guard step.canExecute,
                  !allows(
                      step,
                      featureAccessProvider: featureAccessProvider,
                      featureMutationAccessProvider: featureMutationAccessProvider
                  )
            else { return step }
            var blocked = step
            blocked.availability = .unavailable(L10n.string(
                "actions.feature.unavailable",
                "Diese Funktion ist derzeit nicht verfügbar."
            ))
            blocked.diagnosticDetails.append("featureAccess=denied")
            blocked.diagnosticDetails.append(
                "requiredFeatureIDs=\(step.operation.requiredFeatureIDs.map(\.rawValue).sorted().joined(separator: ","))"
            )
            return blocked
        }
        return result
    }
    @MainActor
    static func allows(
        _ step: WorkspaceAutopilotStep,
        featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider,
        featureMutationAccessProvider: DisplayPilotFeatureRuntimeAccessProvider? = nil
    ) -> Bool {
        let allowsRequiredMutations = step.operation.requiredMutationFeatureIDs.allSatisfy { id in
            if let featureMutationAccessProvider {
                featureMutationAccessProvider(id)
            } else {
                featureAccessProvider(id)
            }
        }
        return step.operation.requiredFeatureIDs.allSatisfy(featureAccessProvider)
            && allowsRequiredMutations
    }
}
