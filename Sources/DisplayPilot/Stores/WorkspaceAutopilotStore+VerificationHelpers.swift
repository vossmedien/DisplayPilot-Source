import Foundation

extension WorkspaceAutopilotStore {
    func applicationIdentifier(for item: WorkspaceLaunchItem) -> String? {
        item.kind == .application ? item.target : item.preferredApplicationBundleIdentifier
    }

    func verifyApplicationAction(_ action: WorkspaceApplicationAction) async -> WorkspaceSceneVerification {
        var state = applicationService.state(bundleIdentifier: action.bundleIdentifier)
        if action.kind == .safelyQuit {
            let deadline = ContinuousClock.now.advanced(by: .seconds(5))
            while case .running = state, ContinuousClock.now < deadline {
                if cancellationRequested, !isRestoringScene { break }
                try? await Task.sleep(for: .milliseconds(100))
                state = applicationService.state(bundleIdentifier: action.bundleIdentifier)
            }
        }
        let matches: Bool
        switch (action.kind, state) {
        case (.hide, .running(isHidden: true)), (.safelyQuit, .notRunning): matches = true
        default: matches = false
        }
        return booleanVerification(
            matches,
            success: action.kind == .hide
                ? copy("verify.appHidden", "Die App ist ausgeblendet.")
                : copy("verify.appQuit", "Die App wurde nach der Dokumentprüfung beendet."),
            failure: copy("verify.appMismatch", "Der App-Zustand weicht von der bestätigten Aktion ab.")
        )
    }

    func exactVerification(matches: Int, total: Int, label: String) -> WorkspaceSceneVerification {
        let diagnostics = ["verified=\(matches)", "expected=\(total)"]
        guard total > 0, matches == total else {
            return .mismatch(copy("verify.targetMismatch", "Mindestens eines der geplanten Ziele weicht ab."), diagnostics: diagnostics)
        }
        return .verified(L10n.format("workspace.scene.verify.targetsSuccess", "%@ wurden vollständig bestätigt.", label), diagnostics: diagnostics)
    }

    func booleanVerification(_ matches: Bool, success: String, failure: String) -> WorkspaceSceneVerification {
        matches
            ? .verified(success, diagnostics: ["verification=matched"])
            : .mismatch(failure, diagnostics: ["verification=mismatch"])
    }
}
