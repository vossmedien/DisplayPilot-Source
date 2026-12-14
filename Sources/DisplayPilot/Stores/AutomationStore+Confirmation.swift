import Foundation

extension AutomationStore {
    /// Retry the observation only. Commands, display toggles and window moves
    /// must never run twice just because a device takes time to report its state.
    func waitForConfirmation(
        _ context: AutomationContext,
        attempts: Int = 20,
        _ confirmed: () async throws -> Bool
    ) async throws {
        let generation = automationRunGeneration
        for attempt in 0...attempts {
            if attempt > 0 { try await Task.sleep(for: .milliseconds(100)) }
            try Task.checkCancellation()
            guard generation == automationRunGeneration, context.featureAccessProvider(.automation)
            else { throw AutomationError.featureUnavailable }
            if try await confirmed() { return }
        }
        throw AutomationError.actionFailed(L10n.string(
            "automation.confirmation.timeout", "Der angeforderte Zustand wurde nicht rechtzeitig bestätigt."
        ))
    }

    func availableDisplay(_ id: String, context: AutomationContext) async throws -> DimmableDisplay {
        var match: DimmableDisplay?
        try await waitForConfirmation(context) {
            match = context.dimmingStore.displays.first { Self.displayKeys(for: $0).contains(id) }
            return match != nil
        }
        guard let match else { throw AutomationError.missingDisplay }
        return match
    }

    func performAwaitingCompletion(
        _ action: AutomationAction,
        context: AutomationContext
    ) async throws {
        guard action.requiredFeatureIDs.allSatisfy(context.featureAccessProvider) else {
            throw AutomationError.featureUnavailable
        }
        guard action.requiredMutationFeatureIDs.allSatisfy(context.featureMutationAccessProvider) else {
            throw AutomationError.featureUnavailable
        }

        switch action {
        case .applyDisplayPreset(let presetID):
            guard let preset = DisplayPreset.preset(withID: presetID) else {
                throw AutomationError.missingDisplayPreset
            }
            let result = await context.displayStore.applyAwaitingCompletion(preset)
            guard result.succeeded else { throw AutomationError.actionFailed(result.message) }
            guard await context.displayStore.waitForDisplayOperationsToSettle() else {
                throw AutomationError.actionFailed(context.displayStore.lastError ?? AutomationError.missingDisplay.localizedDescription)
            }
            if let error = context.displayStore.lastError { throw AutomationError.actionFailed(error) }
        case .setDisplayActive(let displayID, let isActive):
            let result = await context.displayStore.setExternalDisplayKeyAwaitingCompletion(
                displayID,
                isActive: isActive
            )
            guard result.succeeded else { throw AutomationError.actionFailed(result.message) }
            guard await context.displayStore.waitForDisplayOperationsToSettle() else {
                throw AutomationError.actionFailed(context.displayStore.lastError ?? AutomationError.missingDisplay.localizedDescription)
            }
            if let error = context.displayStore.lastError { throw AutomationError.actionFailed(error) }
        case .applyWorkspaceProfile(let id):
            guard let profile = context.workspaceProfileStore.profile(withID: id) else {
                throw AutomationError.missingWorkspaceProfile
            }
            guard let autopilot = context.workspaceAutopilotStore else { throw AutomationError.featureUnavailable }
            let result = await autopilot.applyAwaitingCompletion(profile)
            guard result.succeeded else { throw AutomationError.actionFailed(result.message) }
        case .setBrightness(let displayID, let value):
            let display = try await availableDisplay(displayID, context: context)
            guard await context.dimmingStore.setBrightnessAwaitingHardwareWrite(value, for: display.id) else {
                throw AutomationError.missingDisplay
            }
        case .setScaling(let displayID, let optionID):
            let display = try await availableDisplay(displayID, context: context)
            let scaling = context.scalingStore
            guard !scaling.isWorking, scaling.hasDisplayControlAccess else { throw AutomationError.featureUnavailable }
            let originalGeneration = scaling.operationGeneration
            try await loadScaleOptions(display, context: context, generation: originalGeneration)
            try setScaling(displayID: displayID, optionID: optionID, context: context)
            let generation = scaling.operationGeneration
            try await waitForConfirmation(context) {
                guard !scaling.isWorking else { return false }
                guard scaling.operationGeneration == generation, scaling.hasDisplayControlAccess else {
                    throw AutomationError.featureUnavailable
                }
                if let error = scaling.lastError { throw AutomationError.actionFailed(error) }
                try await loadScaleOptions(display, context: context, generation: generation)
                return scaling.currentOption(for: display)?.id == optionID
            }
        case .switchInput, .readCurrentInputs:
            let input = context.inputSwitchStore
            guard !input.isWorking, !input.isReadingInputs, !input.isSessionSecuritySuspended else {
                throw AutomationError.featureUnavailable
            }
            let active = context.displayStore.snapshot.activeWorkspaceDisplayIDs
            if !active.isEmpty {
                try await waitForConfirmation(context) {
                    active == Set(context.dimmingStore.displays.map(\.id))
                }
            }
            guard !input.isWorking, !input.isReadingInputs, !input.isSessionSecuritySuspended else {
                throw AutomationError.featureUnavailable
            }
            try perform(action, context: context)
            try await waitForConfirmation(context, attempts: 150) { !input.isWorking && !input.isReadingInputs }
            if input.isSessionSecuritySuspended { throw AutomationError.featureUnavailable }
            if let error = input.lastError { throw AutomationError.actionFailed(error) }
        case .runExtension(let extensionID, let commandID):
            guard let runner = context.extensionCommandRunner else { throw AutomationError.extensionUnavailable }
            let result = try await runner.executeAndWait(
                extensionID: DisplayPilotExtensionID(rawValue: extensionID),
                commandID: ExtensionCommandID(rawValue: commandID),
                source: .automation,
                payload: [:]
            )
            guard result.didComplete else { throw AutomationError.extensionUnavailable }
        case .restoreWindowLayout(let snapshotID):
            guard await context.windowLayoutStore.restoreSnapshotAwaitingCompletion(withID: snapshotID) else {
                throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                    ?? AutomationError.missingWindowLayout.localizedDescription)
            }
        case .snapFocusedWindow(let action):
            guard await context.windowLayoutStore.snapFocusedWindowAwaitingCompletion(action) else {
                throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                    ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
            }
        case .applyWindowSnapPreset(let presetID):
            guard let preset = context.windowLayoutStore.customSnapPreset(withID: presetID) else {
                throw AutomationError.missingWindowSnapPreset
            }
            guard await context.windowLayoutStore.applyCustomSnapPresetAwaitingCompletion(preset) else {
                throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                    ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
            }
        case .moveFocusedWindowToDisplay(let displayID):
            guard await context.windowLayoutStore.moveFocusedWindowAwaitingCompletion(toDisplayID: displayID) else {
                throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                    ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
            }
        case .undoLastWindowChange:
            guard await context.windowLayoutStore.undoLastFocusedWindowChangeAwaitingCompletion() else {
                throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                    ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
            }
        case .runShellScript(let command):
            try await runAutomationCommandAwaitingCompletion(command, context: context)
        default:
            try perform(action, context: context)
        }
    }

    private func loadScaleOptions(
        _ display: DimmableDisplay, context: AutomationContext, generation: UInt64
    ) async throws {
        let scaling = context.scalingStore
        let run = automationRunGeneration
        let service = scaling.service
        let options = try await Task.detached(priority: .userInitiated) {
            try service.options(for: display)
        }.value
        guard !Task.isCancelled, automationRunGeneration == run, context.featureAccessProvider(.automation),
              scaling.operationGeneration == generation, scaling.hasDisplayControlAccess, !scaling.isWorking,
              context.dimmingStore.displays.contains(where: { $0.id == display.id })
        else { throw AutomationError.featureUnavailable }
        scaling.optionsByDisplayID[display.id] = options
    }
}
