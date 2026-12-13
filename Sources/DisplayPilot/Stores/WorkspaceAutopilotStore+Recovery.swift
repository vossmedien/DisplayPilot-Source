import Foundation

extension WorkspaceAutopilotStore {
    func restore(_ step: WorkspaceAutopilotStep) async -> WorkspaceSceneRestoreResult {
        guard let snapshot = undoSnapshot else {
            return .degraded(copy("restore.noSnapshot", "Der Wiederherstellungspunkt fehlt."), diagnostics: ["restore=noSnapshot"])
        }
        if restoredStepIDs.contains(step.id) {
            return .restored(copy("restore.idempotent", "Dieser Schritt war bereits sicher wiederhergestellt."), diagnostics: ["restore=idempotent"])
        }
        guard !isSessionSecuritySuspended else {
            return .degraded(
                L10n.string(
                    "sessionSecurity.action.blocked",
                    "Diese Aktion bleibt gesperrt, bis die Benutzersitzung wieder sicher aktiv ist."
                ),
                diagnostics: ["restore=sessionSecurityDenied"]
            )
        }
        guard let featureRecoveryPermit,
              recoveryOperationIsCurrent(featureRecoveryPermit, operation: step.operation)
        else {
            return .degraded(
                L10n.string(
                    "actions.feature.unavailable",
                    "Diese Funktion ist derzeit nicht verfügbar."
                ),
                diagnostics: ["restore=featureRecoveryDenied"]
            )
        }
        defer { dimmingStore.finishWorkspaceRecovery() }
        do {
            let result = try await WorkspaceFeatureRecoveryContext.withPermit(
                featureRecoveryPermit
            ) {
                try await restoreOperation(
                    step,
                    snapshot: snapshot,
                    permit: featureRecoveryPermit
                )
            }
            try requireRecoveryOperationIsCurrent(
                featureRecoveryPermit,
                operation: step.operation
            )
            if result.isComplete {
                restoredStepIDs.insert(step.id)
            }
            return result
        } catch {
            return .degraded(
                copy("restore.attention", "Die Wiederherstellung dieses Schritts braucht Aufmerksamkeit."),
                diagnostics: ["restoreError=\(PrivacyRedactor.redactSensitiveText(error.localizedDescription))"]
            )
        }
    }

    func restoreOperation(
        _ step: WorkspaceAutopilotStep,
        snapshot: WorkspaceAutopilotUndoSnapshot,
        permit: WorkspaceFeatureRecoveryPermit
    ) async throws -> WorkspaceSceneRestoreResult {
        try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
        switch step.operation {
        case .displayPreset:
            try await restoreDisplay(snapshot, permit: permit, operation: step.operation)
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
        case .inputRoute:
            guard let sourceIDs = inputRestoreSourceIDsByStepID[step.id], !sourceIDs.isEmpty else {
                return .degraded(copy("restore.inputsMissing", "Vorherige Monitor-Eingänge fehlen."), diagnostics: ["restore=baselineMissing"])
            }
            try await restoreInputs(
                sourceIDs,
                activeRouteID: snapshot.inputRouteProfileID,
                permit: permit,
                operation: step.operation
            )
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
        case .scaling:
            guard let values = scalingRestoreValuesByStepID[step.id], !values.isEmpty else {
                return .degraded(copy("restore.scalingTargetsMissing", "Nicht alle vorherigen Skalierungsziele sind verbunden."), diagnostics: ["restore=baselineMissing"])
            }
            try await restoreScaling(values, permit: permit, operation: step.operation)
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
        case .brightness:
            guard let values = brightnessRestoreValuesByStepID[step.id], !values.isEmpty else {
                return .degraded(copy("restore.brightnessMismatch", "Nicht alle Helligkeitswerte konnten bestätigt wiederhergestellt werden."), diagnostics: ["restore=baselineMissing"])
            }
            try await applyBrightnessAwaitingWrite(
                values,
                recoveryPermit: permit,
                recoveryOperation: step.operation
            )
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            let targets = mappedBrightnessDisplays(values)
            guard targets.count == values.count,
                  targets.allSatisfy({ abs(dimmingStore.brightness(for: $0.0.id) - $0.1) <= 0.03 })
            else {
                return .degraded(
                    copy("restore.brightnessMismatch", "Nicht alle Helligkeitswerte konnten bestätigt wiederhergestellt werden."),
                    diagnostics: ["restore=brightnessMismatch"]
                )
            }
        case .power:
            guard let values = powerRestoreStatesByStepID[step.id], !values.isEmpty else {
                return .degraded(copy("restore.powerMissing", "Vorherige Monitor-Stromzustände fehlen."), diagnostics: ["restore=baselineMissing"])
            }
            try await restorePower(values, permit: permit, operation: step.operation)
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            return .degraded(
                copy("restore.powerUnverifiable", "Der vorherige Strombefehl wurde gesendet; der physische Zustand muss geprüft werden."),
                diagnostics: ["restore=commandAcknowledged", "physicalReadback=unavailable"]
            )
        case .launch(let item):
            let result = try await restoreLaunch(
                item,
                stepID: step.id,
                snapshot: snapshot,
                permit: permit,
                operation: step.operation
            )
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            return result
        case .windowLayout:
            guard let layout = snapshot.windowLayout else {
                throw WorkspaceAutopilotExecutionError.failed(copy("restore.windowFailed", "Fensterlayout konnte nicht zurückgesetzt werden."))
            }
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            let didRestore = await windowLayoutStore.restoreAwaitingCompletion(snapshot: layout)
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            guard didRestore else {
                throw WorkspaceAutopilotExecutionError.failed(copy("restore.windowFailed", "Fensterlayout konnte nicht zurückgesetzt werden."))
            }
            let actual = try windowRecoveryService.captureLayout(named: "DisplayPilot Restore Verify")
            let verification = WorkspaceSceneWindowLayoutVerifier.verify(target: layout, actual: actual)
            guard verification.isVerified else {
                return .degraded(
                    copy("restore.windowMismatch", "Das vorherige Fensterlayout konnte nicht vollständig bestätigt werden."),
                    diagnostics: ["missing=\(verification.missing)", "misplaced=\(verification.misplaced)"]
                )
            }
        case .windowSwitcher:
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            windowSwitcherStore.setSettings(snapshot.windowSwitcherScope.applying(to: windowSwitcherStore.settings))
        case .menuBar:
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            menuBarControlStore.applyConfiguration(snapshot.menuBarConfiguration)
        case .clipboardRules:
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            settingsStore.updateClipboardSettings { $0.appRules = snapshot.clipboardAppRules }
        case .presentation:
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            settingsStore.updatePrivacyGuardSettings { $0.presentation = snapshot.presentation }
        case .alwaysAwake:
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            alwaysAwakeStore.setEnabled(snapshot.alwaysAwakeEnabled)
            if let error = alwaysAwakeStore.lastError { throw WorkspaceAutopilotExecutionError.failed(error) }
        case .appAction(let action):
            let result = try await restoreApplication(
                action,
                stepID: step.id,
                snapshot: snapshot,
                permit: permit,
                operation: step.operation
            )
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            return result
        case .automationRules(let ids):
            let selected = Set(ids)
            try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
            automationClient.restoreRuleStates(
                snapshot.automationRuleEnabledByID.filter { selected.contains($0.key) }
            )
            let matches = ids.allSatisfy { id in
                guard let expected = snapshot.automationRuleEnabledByID[id] else { return false }
                if expected, !automationClient.availableRuleIDs.contains(id) { return false }
                return automationClient.enabledStateByRuleID[id] == expected
            }
            guard matches else {
                return .degraded(
                    copy("restore.automationMismatch", "Nicht alle ausgewählten Automationen wurden wiederhergestellt."),
                    diagnostics: ["restore=automationMismatch"]
                )
            }
        case .appVolumes:
            if let previous = snapshot.appVolume, let store = AppVolumeStore.shared {
                try requireRecoveryOperationIsCurrent(permit, operation: step.operation)
                store.replaceSettings(previous)
                guard store.settings == previous.normalized() else {
                    return .degraded(copy("restore.appVolumeMismatch", "Die App-Lautstärken wurden nicht vollständig wiederhergestellt."), diagnostics: ["restore=appVolumeMismatch"])
                }
            }
        case .audioOutput, .focusShortcut:
            return .restored(copy("restore.handoffNoChange", "Der nicht unterstützte Handoff hat keinen Zustand verändert."), diagnostics: ["restore=noChange"])
        }
        return .restored(copy("restore.success", "Der vorherige Zustand wurde wiederhergestellt."), diagnostics: ["restore=verified"])
    }

    func restoreUndoSnapshot(message: String? = nil) async {
        guard let plan = restorePlan ?? previewPlan, undoSnapshot != nil else {
            executionTask = nil
            return
        }
        isRunning = true
        lastError = nil
        let steps = plan.steps.filter { appliedStepIDs.contains($0.id) }
        let report = await WorkspaceScenePipelineRunner().rollback(steps, client: self) { [weak self] event in
            self?.handlePipelineEvent(event)
        }
        completion = report.completion
        appliedStepIDs = Set(report.retainedStepIDs)
        canUndo = !appliedStepIDs.isEmpty
        if appliedStepIDs.isEmpty {
            restorePlan = nil
            revokeFeatureRecoveryPermit()
        }
        restoreActiveProfileFromSnapshot()
        if appliedStepIDs.isEmpty {
            openedLaunchStepIDs = []
            launchBaselineStateByStepID = [:]
            relaunchedLaunchStepIDs = []
            appliedApplicationActionStepIDs = []
            applicationBaselineStateByStepID = [:]
            completedSafelyQuitStepIDs = []
            relaunchedApplicationActionStepIDs = []
        }
        if report.completion == .rolledBack {
            lastMessage = message ?? copy("restore.workspaceSuccess", "Der vorherige Workspace-Zustand wurde wiederhergestellt.")
        }
        else { lastError = L10n.string("workspace.scene.result.restoreDegraded", "Mindestens eine Wiederherstellung braucht Aufmerksamkeit. Öffne die Diagnose.") }
        isRunning = false
        cancellationRequested = false
        isRestoringScene = false
        executionTask = nil
    }
}
