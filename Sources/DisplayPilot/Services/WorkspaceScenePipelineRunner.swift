import Foundation

@MainActor
struct WorkspaceScenePipelineRunner {
    typealias EventHandler = (WorkspaceScenePipelineEvent) -> Void

    func run(
        _ plan: WorkspaceAutopilotPlan,
        client: any WorkspaceScenePipelineClient,
        shouldCancel: @escaping () -> Bool = { false },
        onEvent: EventHandler
    ) async -> WorkspaceSceneRunReport {
        onEvent(.phase(.preflight))
        var runnable: [WorkspaceAutopilotStep] = []
        var unsupported = false
        var denied = false

        for (index, step) in plan.steps.enumerated() {
            guard !cancellationRequested(shouldCancel) else {
                emitCancellationSkipped(runnable + Array(plan.steps.dropFirst(index)), onEvent: onEvent)
                return cancelledReport(applied: [], unsupported: unsupported, onEvent: onEvent)
            }
            guard step.canExecute else {
                unsupported = true
                emitUnavailable(step, onEvent: onEvent)
                continue
            }
            switch await client.preflight(step) {
            case .ready(let explanation, let diagnostics):
                runnable.append(step)
                emit(step, .pending, explanation, diagnostics, false, onEvent)
            case .unsupported(let explanation, let diagnostics):
                unsupported = true
                emit(step, .skipped, explanation, diagnostics, false, onEvent)
            case .denied(let explanation, let diagnostics):
                denied = true
                emit(step, .failed, explanation, diagnostics, false, onEvent)
            }
        }
        if cancellationRequested(shouldCancel) {
            emitCancellationSkipped(runnable, onEvent: onEvent)
            return cancelledReport(applied: [], unsupported: unsupported, onEvent: onEvent)
        }

        guard !denied else {
            for step in runnable {
                emit(
                    step,
                    .skipped,
                    L10n.string("workspace.scene.preflightStopped", "Der Plan wurde vor Änderungen sicher gestoppt."),
                    ["preflight=denied"],
                    false,
                    onEvent
                )
            }
            onEvent(.phase(.result))
            return WorkspaceSceneRunReport(
                completion: .failed,
                appliedStepIDs: [],
                retainedStepIDs: [],
                hadUnsupportedSteps: unsupported
            )
        }

        onEvent(.phase(.plan))
        guard !runnable.isEmpty else {
            onEvent(.progress(1))
            onEvent(.phase(.result))
            return WorkspaceSceneRunReport(
                completion: .degraded,
                appliedStepIDs: [],
                retainedStepIDs: [],
                hadUnsupportedSteps: true
            )
        }

        onEvent(.phase(.apply))
        var applied: [WorkspaceAutopilotStep] = []
        for (index, step) in runnable.enumerated() {
            guard !cancellationRequested(shouldCancel) else {
                emitCancellationSkipped(Array(runnable.dropFirst(index)), onEvent: onEvent)
                return await rollbackAfterInterruption(
                    candidates: applied,
                    failedStepID: nil,
                    cancelled: true,
                    unsupported: unsupported,
                    client: client,
                    onEvent: onEvent
                )
            }
            emit(step, .running, step.explanation, [], true, onEvent)
            do {
                let explanation = try await client.apply(step) ?? L10n.string(
                    "workspace.scene.applied",
                    "Änderung angewendet; DisplayPilot prüft jetzt den Zielzustand."
                )
                applied.append(step)
                emit(step, .success, explanation, [], false, onEvent)
                onEvent(.progress(Double(index + 1) / Double(runnable.count * 2)))
            } catch is CancellationError {
                emitCancellationSkipped(Array(runnable.dropFirst(index + 1)), onEvent: onEvent)
                return await rollbackAfterInterruption(
                    candidates: applied + [step],
                    failedStepID: nil,
                    cancelled: true,
                    unsupported: unsupported,
                    client: client,
                    onEvent: onEvent
                )
            } catch {
                let detail = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
                emit(
                    step,
                    .failed,
                    L10n.string("workspace.scene.applyFailed", "Die Änderung konnte nicht sicher angewendet werden."),
                    ["applyError=\(detail)"],
                    false,
                    onEvent
                )
                emitCancellationSkipped(Array(runnable.dropFirst(index + 1)), onEvent: onEvent)
                return await rollbackAfterInterruption(
                    candidates: applied + [step],
                    failedStepID: step.id,
                    cancelled: false,
                    unsupported: unsupported,
                    client: client,
                    onEvent: onEvent
                )
            }
        }

        onEvent(.phase(.verify))
        var degraded = unsupported
        for (index, step) in applied.enumerated() {
            guard !cancellationRequested(shouldCancel) else {
                return await rollbackAfterInterruption(
                    candidates: applied,
                    failedStepID: nil,
                    cancelled: true,
                    unsupported: unsupported,
                    client: client,
                    onEvent: onEvent
                )
            }
            emit(
                step,
                .running,
                L10n.string("workspace.scene.verifying", "DisplayPilot prüft den erreichten Zustand."),
                [],
                false,
                onEvent
            )
            let verification = await client.verify(step)
            guard !cancellationRequested(shouldCancel) else {
                return await rollbackAfterInterruption(
                    candidates: applied,
                    failedStepID: nil,
                    cancelled: true,
                    unsupported: unsupported,
                    client: client,
                    onEvent: onEvent
                )
            }
            degraded = degraded || verification.outcome == .degraded
            emit(step, verification.outcome, verification.explanation, verification.diagnostics, false, onEvent)
            let progress = Double(runnable.count + index + 1) / Double(runnable.count * 2)
            onEvent(.progress(progress))
        }

        onEvent(.phase(.result))
        return WorkspaceSceneRunReport(
            completion: degraded ? .degraded : .success,
            appliedStepIDs: applied.map(\.id),
            retainedStepIDs: applied.map(\.id),
            hadUnsupportedSteps: unsupported
        )
    }

}
