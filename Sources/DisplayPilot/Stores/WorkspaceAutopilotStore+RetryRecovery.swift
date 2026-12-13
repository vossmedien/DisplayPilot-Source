import Foundation

struct WorkspaceSceneRecoveryContext {
    var undoSnapshot: WorkspaceAutopilotUndoSnapshot?
    var openedLaunchStepIDs: Set<String>
    var launchBaselineStateByStepID: [String: WorkspaceApplicationRuntimeState]
    var relaunchedLaunchStepIDs: Set<String>
    var appliedApplicationActionStepIDs: Set<String>
    var applicationBaselineStateByStepID: [String: WorkspaceApplicationRuntimeState]
    var completedSafelyQuitStepIDs: Set<String>
    var relaunchedApplicationActionStepIDs: Set<String>
    var powerTargetStatesByStepID: [String: [String: DisplayPowerCommandState]]
    var powerRestoreStatesByStepID: [String: [String: DisplayPowerCommandState]]
    var inputRestoreSourceIDsByStepID: [String: [String: String]]
    var scalingRestoreValuesByStepID: [String: [String: String]]
    var brightnessRestoreValuesByStepID: [String: [String: Double]]
    var restoredStepIDs: Set<String>

    func mergingRetryBaseline(
        for step: WorkspaceAutopilotStep,
        from retry: WorkspaceSceneRecoveryContext
    ) -> WorkspaceSceneRecoveryContext {
        var merged = self
        if merged.undoSnapshot == nil { merged.undoSnapshot = retry.undoSnapshot }
        merged.restoredStepIDs.remove(step.id)
        switch step.operation {
        case .displayPreset:
            if merged.undoSnapshot?.displayPresetID == nil {
                merged.undoSnapshot?.displayPresetID = retry.undoSnapshot?.displayPresetID
            }
        case .inputRoute:
            merged.inputRestoreSourceIDsByStepID.fillMissing(
                step.id,
                value: retry.inputRestoreSourceIDsByStepID[step.id]
            )
            merged.undoSnapshot?.inputSourceIDByDeviceID.fillMissing(
                from: retry.undoSnapshot?.inputSourceIDByDeviceID ?? [:]
            )
        case .scaling:
            merged.scalingRestoreValuesByStepID.fillMissing(
                step.id,
                value: retry.scalingRestoreValuesByStepID[step.id]
            )
        case .brightness:
            merged.brightnessRestoreValuesByStepID.fillMissing(
                step.id,
                value: retry.brightnessRestoreValuesByStepID[step.id]
            )
        case .power:
            merged.powerTargetStatesByStepID.fillMissing(
                step.id,
                value: retry.powerTargetStatesByStepID[step.id]
            )
            merged.powerRestoreStatesByStepID.fillMissing(
                step.id,
                value: retry.powerRestoreStatesByStepID[step.id]
            )
        case .launch:
            merged.copyLaunchTracking(for: step.id, from: retry)
        case .windowLayout:
            if merged.undoSnapshot?.windowLayout == nil {
                merged.undoSnapshot?.windowLayout = retry.undoSnapshot?.windowLayout
            }
        case .appAction:
            merged.copyApplicationTracking(for: step.id, from: retry)
        case .automationRules(let ids):
            let retryStates = retry.undoSnapshot?.automationRuleEnabledByID ?? [:]
            for id in ids where merged.undoSnapshot?.automationRuleEnabledByID[id] == nil {
                merged.undoSnapshot?.automationRuleEnabledByID[id] = retryStates[id]
            }
        case .appVolumes:
            if merged.undoSnapshot?.appVolume == nil {
                merged.undoSnapshot?.appVolume = retry.undoSnapshot?.appVolume
            }
        case .windowSwitcher, .menuBar, .clipboardRules, .presentation, .alwaysAwake,
             .audioOutput, .focusShortcut:
            break
        }
        return merged
    }

    private mutating func copyLaunchTracking(
        for stepID: String,
        from retry: WorkspaceSceneRecoveryContext
    ) {
        if retry.openedLaunchStepIDs.contains(stepID) { openedLaunchStepIDs.insert(stepID) }
        launchBaselineStateByStepID.fillMissing(
            stepID,
            value: retry.launchBaselineStateByStepID[stepID]
        )
        if retry.relaunchedLaunchStepIDs.contains(stepID) { relaunchedLaunchStepIDs.insert(stepID) }
    }

    private mutating func copyApplicationTracking(
        for stepID: String,
        from retry: WorkspaceSceneRecoveryContext
    ) {
        if retry.appliedApplicationActionStepIDs.contains(stepID) {
            appliedApplicationActionStepIDs.insert(stepID)
        }
        applicationBaselineStateByStepID.fillMissing(
            stepID,
            value: retry.applicationBaselineStateByStepID[stepID]
        )
        if retry.completedSafelyQuitStepIDs.contains(stepID) {
            completedSafelyQuitStepIDs.insert(stepID)
        }
        if retry.relaunchedApplicationActionStepIDs.contains(stepID) {
            relaunchedApplicationActionStepIDs.insert(stepID)
        }
    }
}

private extension Dictionary {
    mutating func fillMissing(from values: Self) {
        for (key, value) in values where self[key] == nil { self[key] = value }
    }

    mutating func fillMissing(_ key: Key, value: Value?) {
        guard self[key] == nil, let value else { return }
        self[key] = value
    }
}

enum WorkspaceSceneRetryRetention {
    static func shouldRetain(
        wasAppliedBeforeRetry: Bool,
        report: WorkspaceSceneRunReport,
        stepID: String
    ) -> Bool {
        wasAppliedBeforeRetry || report.retainedStepIDs.contains(stepID)
    }
}

enum WorkspaceSceneRetryPolicy {
    static func canRun(
        _ step: WorkspaceAutopilotStep,
        confirmsRiskyAction: Bool
    ) -> Bool {
        !step.requiresConfirmation || confirmsRiskyAction
    }
}

extension WorkspaceAutopilotStore {
    func beginRetryRecoveryContext() -> WorkspaceSceneRecoveryContext {
        let preserved = recoveryContext()
        undoSnapshot = captureUndoSnapshot()
        resetRetryRecoveryTracking()
        return preserved
    }

    func finishRetryRecoveryContext(
        _ preserved: WorkspaceSceneRecoveryContext,
        retry: WorkspaceSceneRecoveryContext,
        step: WorkspaceAutopilotStep,
        adoptsRetryBaseline: Bool
    ) {
        let context = adoptsRetryBaseline
            ? preserved.mergingRetryBaseline(for: step, from: retry)
            : preserved
        installRecoveryContext(context)
    }

    func recoveryContext() -> WorkspaceSceneRecoveryContext {
        WorkspaceSceneRecoveryContext(
            undoSnapshot: undoSnapshot,
            openedLaunchStepIDs: openedLaunchStepIDs,
            launchBaselineStateByStepID: launchBaselineStateByStepID,
            relaunchedLaunchStepIDs: relaunchedLaunchStepIDs,
            appliedApplicationActionStepIDs: appliedApplicationActionStepIDs,
            applicationBaselineStateByStepID: applicationBaselineStateByStepID,
            completedSafelyQuitStepIDs: completedSafelyQuitStepIDs,
            relaunchedApplicationActionStepIDs: relaunchedApplicationActionStepIDs,
            powerTargetStatesByStepID: powerTargetStatesByStepID,
            powerRestoreStatesByStepID: powerRestoreStatesByStepID,
            inputRestoreSourceIDsByStepID: inputRestoreSourceIDsByStepID,
            scalingRestoreValuesByStepID: scalingRestoreValuesByStepID,
            brightnessRestoreValuesByStepID: brightnessRestoreValuesByStepID,
            restoredStepIDs: restoredStepIDs
        )
    }

    func installRecoveryContext(_ context: WorkspaceSceneRecoveryContext) {
        undoSnapshot = context.undoSnapshot
        openedLaunchStepIDs = context.openedLaunchStepIDs
        launchBaselineStateByStepID = context.launchBaselineStateByStepID
        relaunchedLaunchStepIDs = context.relaunchedLaunchStepIDs
        appliedApplicationActionStepIDs = context.appliedApplicationActionStepIDs
        applicationBaselineStateByStepID = context.applicationBaselineStateByStepID
        completedSafelyQuitStepIDs = context.completedSafelyQuitStepIDs
        relaunchedApplicationActionStepIDs = context.relaunchedApplicationActionStepIDs
        powerTargetStatesByStepID = context.powerTargetStatesByStepID
        powerRestoreStatesByStepID = context.powerRestoreStatesByStepID
        inputRestoreSourceIDsByStepID = context.inputRestoreSourceIDsByStepID
        scalingRestoreValuesByStepID = context.scalingRestoreValuesByStepID
        brightnessRestoreValuesByStepID = context.brightnessRestoreValuesByStepID
        restoredStepIDs = context.restoredStepIDs
    }

    private func resetRetryRecoveryTracking() {
        openedLaunchStepIDs = []
        launchBaselineStateByStepID = [:]
        relaunchedLaunchStepIDs = []
        appliedApplicationActionStepIDs = []
        applicationBaselineStateByStepID = [:]
        completedSafelyQuitStepIDs = []
        relaunchedApplicationActionStepIDs = []
        powerTargetStatesByStepID = [:]
        powerRestoreStatesByStepID = [:]
        inputRestoreSourceIDsByStepID = [:]
        scalingRestoreValuesByStepID = [:]
        brightnessRestoreValuesByStepID = [:]
        restoredStepIDs = []
    }
}
