import Foundation

extension WorkspaceAutopilotStore {
    func restoreLaunch(
        _ item: WorkspaceLaunchItem,
        stepID: String,
        snapshot: WorkspaceAutopilotUndoSnapshot,
        permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) async throws -> WorkspaceSceneRestoreResult {
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        guard openedLaunchStepIDs.contains(stepID) else {
            return .restored(
                copy("restore.launchNoMutation", "Das Ziel wurde nicht geöffnet; keine Wiederherstellung nötig."),
                diagnostics: ["restore=noMutation"]
            )
        }
        let identifier = applicationIdentifier(for: item)
        if let identifier {
            let baseline = launchBaselineStateByStepID[stepID] ?? snapshot.applicationState(
                bundleIdentifier: identifier
            )
            if case .notRunning = baseline,
               case .notRunning = applicationService.state(bundleIdentifier: identifier) {
                try requireRecoveryOperationIsCurrent(permit, operation: operation)
                openedLaunchStepIDs.remove(stepID)
                return .restored(
                    copy("restore.launchClosed", "Die zuvor nicht laufende Ziel-App ist wieder beendet."),
                    diagnostics: ["restore=appNotRunning"]
                )
            }
            if case .running(let wasHidden) = baseline {
                if case .notRunning = applicationService.state(bundleIdentifier: identifier) {
                    try requireRecoveryOperationIsCurrent(permit, operation: operation)
                    try await applicationService.relaunch(bundleIdentifier: identifier)
                    try requireRecoveryOperationIsCurrent(permit, operation: operation)
                    relaunchedLaunchStepIDs.insert(stepID)
                }
                try restoreVisibility(
                    bundleIdentifier: identifier,
                    wasHidden: wasHidden,
                    permit: permit,
                    operation: operation
                )
                if relaunchedLaunchStepIDs.contains(stepID) {
                    return .degraded(
                        copy("restore.appRelaunched", "Die App wurde erneut gestartet; ihr exakter vorheriger Fensterzustand lässt sich durch macOS nicht garantieren."),
                        diagnostics: ["restore=appRelaunched"]
                    )
                }
                if item.kind == .application {
                    return .restored(
                        copy("restore.appVisibility", "Der vorherige Sichtbarkeitszustand der App wurde wiederhergestellt."),
                        diagnostics: ["restore=appVisibility"]
                    )
                }
                return .degraded(
                    copy("restore.launchRetained", "Das geöffnete Ziel bleibt bestehen, weil DisplayPilot Inhalte nicht automatisch schließt."),
                    diagnostics: ["restore=handoffRetained"]
                )
            }
            if case .running(isHidden: false) = applicationService.state(bundleIdentifier: identifier) {
                try requireRecoveryOperationIsCurrent(permit, operation: operation)
                try applicationService.hide(bundleIdentifier: identifier)
            }
            return .degraded(
                copy("restore.launchHidden", "Die neu gestartete App wurde sicher ausgeblendet; Dokumente blieben unangetastet."),
                diagnostics: ["restore=appHidden"]
            )
        }
        return .degraded(
            copy("restore.launchRetained", "Das geöffnete Ziel bleibt bestehen, weil DisplayPilot Inhalte nicht automatisch schließt."),
            diagnostics: ["restore=handoffRetained"]
        )
    }

    func restoreVisibility(
        bundleIdentifier: String,
        wasHidden: Bool,
        permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) throws {
        if wasHidden,
           case .running(isHidden: false) = applicationService.state(bundleIdentifier: bundleIdentifier) {
            try requireRecoveryOperationIsCurrent(permit, operation: operation)
            try applicationService.hide(bundleIdentifier: bundleIdentifier)
        } else if !wasHidden,
                  case .running(isHidden: true) = applicationService.state(bundleIdentifier: bundleIdentifier) {
            try requireRecoveryOperationIsCurrent(permit, operation: operation)
            try applicationService.unhide(bundleIdentifier: bundleIdentifier)
        }
    }

    func restoreApplication(
        _ action: WorkspaceApplicationAction,
        stepID: String,
        snapshot: WorkspaceAutopilotUndoSnapshot,
        permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) async throws -> WorkspaceSceneRestoreResult {
        try requireRecoveryOperationIsCurrent(permit, operation: operation)
        guard appliedApplicationActionStepIDs.contains(stepID) else {
            return .restored(
                copy("restore.appNoMutation", "Die App-Aktion hat keinen Zustand verändert."),
                diagnostics: ["restore=noMutation"]
            )
        }
        let identifier = action.bundleIdentifier
        let baseline = applicationBaselineStateByStepID[stepID] ?? snapshot.applicationState(
            bundleIdentifier: identifier
        )
        guard case .running(let wasHidden) = baseline else {
            return .degraded(
                copy("restore.launchRetained", "Das geöffnete Ziel bleibt bestehen, weil DisplayPilot Inhalte nicht automatisch schließt."),
                diagnostics: ["restore=baselineNotRunning"]
            )
        }
        switch action.kind {
        case .hide:
            if case .notRunning = applicationService.state(bundleIdentifier: identifier) {
                try requireRecoveryOperationIsCurrent(permit, operation: operation)
                try await applicationService.relaunch(bundleIdentifier: identifier)
                try requireRecoveryOperationIsCurrent(permit, operation: operation)
                relaunchedApplicationActionStepIDs.insert(stepID)
            }
            try restoreVisibility(
                bundleIdentifier: identifier,
                wasHidden: wasHidden,
                permit: permit,
                operation: operation
            )
            if relaunchedApplicationActionStepIDs.contains(stepID) {
                return .degraded(
                    copy("restore.appRelaunched", "Die App wurde erneut gestartet; ihr exakter vorheriger Fensterzustand lässt sich durch macOS nicht garantieren."),
                    diagnostics: ["restore=appRelaunched"]
                )
            }
            return .restored(copy("restore.appVisibility", "Der vorherige Sichtbarkeitszustand der App wurde wiederhergestellt."), diagnostics: ["restore=appVisibility"])
        case .safelyQuit:
            if case .notRunning = applicationService.state(bundleIdentifier: identifier) {
                try requireRecoveryOperationIsCurrent(permit, operation: operation)
                completedSafelyQuitStepIDs.insert(stepID)
                try requireRecoveryOperationIsCurrent(permit, operation: operation)
                try await applicationService.relaunch(bundleIdentifier: identifier)
                try requireRecoveryOperationIsCurrent(permit, operation: operation)
                relaunchedApplicationActionStepIDs.insert(stepID)
            }
            try restoreVisibility(
                bundleIdentifier: identifier,
                wasHidden: wasHidden,
                permit: permit,
                operation: operation
            )
            guard completedSafelyQuitStepIDs.contains(stepID) else {
                return .restored(
                    copy("restore.appVisibility", "Der vorherige Sichtbarkeitszustand der App wurde wiederhergestellt."),
                    diagnostics: ["restore=appVisibility"]
                )
            }
            return .degraded(
                copy("restore.appRelaunched", "Die App wurde erneut gestartet; ihr exakter vorheriger Fensterzustand lässt sich durch macOS nicht garantieren."),
                diagnostics: ["restore=appRelaunched"]
            )
        }
    }
}
