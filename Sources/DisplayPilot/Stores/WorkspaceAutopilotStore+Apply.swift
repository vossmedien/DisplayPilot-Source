import Foundation

extension WorkspaceAutopilotStore: WorkspaceScenePipelineClient {
    func apply(_ step: WorkspaceAutopilotStep) async throws -> String? {
        guard WorkspaceFeatureAccessPolicy.allows(
            step,
            featureAccessProvider: featureAccessProvider,
            featureMutationAccessProvider: featureMutationAccessProvider
        ) else {
            throw WorkspaceAutopilotExecutionError.failed(L10n.string(
                "actions.feature.unavailable",
                "Diese Funktion ist derzeit nicht verfügbar."
            ))
        }
        restoredStepIDs.remove(step.id)
        switch step.operation {
        case .displayPreset(let id):
            guard let preset = DisplayPreset.preset(withID: id) else {
                throw WorkspaceAutopilotExecutionError.failed(copy("apply.displayMissing", "Display-Preset fehlt."))
            }
            let result = await displayStore.applyAwaitingCompletion(preset)
            guard result.succeeded else { throw WorkspaceAutopilotExecutionError.failed(result.message) }
            refreshDisplays()
            return result.message
        case .inputRoute(let id):
            guard let route = inputSwitchStore.routingProfile(withID: id) else {
                throw WorkspaceAutopilotExecutionError.failed(copy("apply.inputMissing", "Eingangsroute fehlt."))
            }
            let devices = inputSwitchStore.connectedDevices(for: dimmingStore.displays)
            guard !devices.isEmpty else {
                throw WorkspaceAutopilotExecutionError.failed(copy("apply.noInputDisplay", "Kein steuerbares Display verfügbar."))
            }
            inputSwitchStore.switchAll(to: route, devices: devices)
            try await waitWhile("Display-Eingänge", timeout: 20) { self.inputSwitchStore.isWorking }
            if let error = inputSwitchStore.lastError { throw WorkspaceAutopilotExecutionError.failed(error) }
        case .scaling(let values):
            scalingStore.applyStoredOptions(values, to: dimmingStore.displays, refreshDisplays: refreshDisplays)
            try await waitWhile("Skalierung", timeout: 20) { self.scalingStore.isWorking }
            if let error = scalingStore.lastError { throw WorkspaceAutopilotExecutionError.failed(error) }
        case .brightness(let values):
            try await applyBrightnessAwaitingWrite(values)
        case .power(let values):
            guard await inputSwitchStore.setPowerStatesAwaitingCompletion(
                values,
                displays: dimmingStore.displays
            ) > 0 else {
                throw WorkspaceAutopilotExecutionError.failed(copy("apply.noPowerDisplay", "Kein steuerbares Display für den Stromstatus verfügbar."))
            }
            if let error = inputSwitchStore.lastError { throw WorkspaceAutopilotExecutionError.failed(error) }
        case .launch(let item):
            let launchInterval = DisplayPilotPerformanceTracer.begin(
                "Workspace-Scene-App-Launch",
                budgetMilliseconds: 60_000
            )
            defer { DisplayPilotPerformanceTracer.end(launchInterval) }
            guard item.isSafeSceneTarget else { throw WorkspaceApplicationError.invalidTarget }
            if let identifier = applicationIdentifier(for: item) {
                launchBaselineStateByStepID[step.id] = applicationService.state(bundleIdentifier: identifier)
            }
            openedLaunchStepIDs.insert(step.id)
            _ = try await applicationService.open(item)
        case .windowLayout(let id):
            guard await windowLayoutStore.restoreSnapshotAwaitingCompletion(
                withID: id,
                displaySnapshot: displayStore.snapshot
            ) else {
                throw WorkspaceAutopilotExecutionError.failed(
                    windowLayoutStore.lastError ?? "Fensterlayout konnte nicht wiederhergestellt werden."
                )
            }
        case .windowSwitcher(let scope):
            windowSwitcherStore.setSettings(scope.applying(to: windowSwitcherStore.settings))
        case .menuBar(let configuration):
            menuBarControlStore.applyConfiguration(configuration)
        case .clipboardRules(let rules):
            settingsStore.updateClipboardSettings { $0.appRules = rules }
        case .presentation(let preference, let duration):
            applyPresentation(preference, duration: duration)
        case .alwaysAwake(let enabled):
            alwaysAwakeStore.setEnabled(enabled)
            if let error = alwaysAwakeStore.lastError { throw WorkspaceAutopilotExecutionError.failed(error) }
        case .appAction(let action):
            try await applicationService.preflight(action)
            applicationBaselineStateByStepID[step.id] = applicationService.state(
                bundleIdentifier: action.bundleIdentifier
            )
            appliedApplicationActionStepIDs.insert(step.id)
            if action.kind == .hide { try applicationService.hide(bundleIdentifier: action.bundleIdentifier) }
            else {
                try await applicationService.safelyQuit(bundleIdentifier: action.bundleIdentifier)
                completedSafelyQuitStepIDs.insert(step.id)
            }
        case .automationRules(let ids):
            automationClient.enableRules(ids)
        case .appVolumes(let commands):
            guard let store = AppVolumeStore.shared, commands.allSatisfy({ store.apply($0) }) else {
                throw WorkspaceAutopilotExecutionError.failed(copy("apply.appVolumeUnavailable", "Lautstärke pro App ist ausgeschaltet."))
            }
        case .audioOutput, .focusShortcut:
            throw WorkspaceAutopilotExecutionError.failed(copy("apply.systemUnavailable", "Diese Systemfunktion ist nicht sicher verfügbar."))
        }
        return L10n.string("workspace.scene.applied", "Änderung angewendet; DisplayPilot prüft jetzt den Zielzustand.")
    }

    func applyBrightnessAwaitingWrite(
        _ values: [String: Double],
        recoveryPermit: WorkspaceFeatureRecoveryPermit? = nil,
        recoveryOperation: WorkspaceAutopilotOperation? = nil
    ) async throws {
        var applied = 0
        for display in dimmingStore.displays {
            if cancellationRequested, !isRestoringScene { throw CancellationError() }
            try Task.checkCancellation()
            let keys = DisplayScalingStore.profileKeys(for: display)
            guard let value = keys.compactMap({ values[$0] }).first else { continue }
            if let recoveryPermit, let recoveryOperation {
                try requireRecoveryOperationIsCurrent(
                    recoveryPermit,
                    operation: recoveryOperation
                )
            }
            let didApply = await dimmingStore.setBrightnessAwaitingHardwareWrite(
                value,
                for: display.id
            )
            if let recoveryPermit, let recoveryOperation {
                try requireRecoveryOperationIsCurrent(
                    recoveryPermit,
                    operation: recoveryOperation
                )
            }
            guard didApply else {
                throw WorkspaceAutopilotExecutionError.failed(copy("apply.brightnessUnconfirmed", "Helligkeitsziel wurde nicht bestätigt."))
            }
            applied += 1
        }
        guard applied > 0 else {
            throw WorkspaceAutopilotExecutionError.failed(copy("apply.brightnessMissing", "Kein passendes Display für die Helligkeit gefunden."))
        }
    }

    func waitWhile(_ title: String, timeout: TimeInterval, condition: @escaping () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: .seconds(timeout))
        while condition() {
            if cancellationRequested, !isRestoringScene { throw CancellationError() }
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw WorkspaceAutopilotExecutionError.timedOut(title) }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    func refreshDisplays() {
        displayStore.refresh()
        dimmingStore.refreshDisplays()
        scalingStore.refresh(displays: dimmingStore.displays)
    }

    func applyPresentation(_ preference: WorkspacePresentationPreference, duration: TimeInterval?) {
        if preference == .activate { privacyGuardStore.activatePresentationMode(duration: duration) }
        if preference == .deactivate { privacyGuardStore.deactivatePresentationMode() }
    }
}

enum WorkspaceAutopilotExecutionError: LocalizedError {
    case failed(String)
    case timedOut(String)

    var errorDescription: String? {
        switch self {
        case .failed(let message): message
        case .timedOut(let operation): L10n.format("workspace.scene.apply.timeout", "Zeitüberschreitung bei %@.", operation)
        }
    }
}
