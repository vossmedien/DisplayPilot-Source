import Foundation

@MainActor
extension WorkspaceScenePipelineRunner {
    func rollback(
        _ steps: [WorkspaceAutopilotStep],
        client: any WorkspaceScenePipelineClient,
        onEvent: EventHandler
    ) async -> WorkspaceSceneRunReport {
        onEvent(.phase(.rollback))
        var complete = true
        var retained: [String] = []
        for step in uniqueReversed(steps) {
            let restore = await client.restore(step)
            complete = complete && restore.isComplete
            if !restore.isComplete { retained.append(step.id) }
            emit(
                step,
                restore.isComplete ? .success : .degraded,
                restore.explanation,
                restore.diagnostics,
                false,
                onEvent
            )
        }
        onEvent(.progress(1))
        onEvent(.phase(.result))
        return WorkspaceSceneRunReport(
            completion: complete ? .rolledBack : .restoreDegraded,
            appliedStepIDs: steps.map(\.id),
            retainedStepIDs: retained,
            hadUnsupportedSteps: false
        )
    }

    func rollbackAfterInterruption(
        candidates: [WorkspaceAutopilotStep],
        failedStepID: String?,
        cancelled: Bool,
        unsupported: Bool,
        client: any WorkspaceScenePipelineClient,
        onEvent: EventHandler
    ) async -> WorkspaceSceneRunReport {
        onEvent(.phase(.rollback))
        var restoreComplete = true
        var retained: [String] = []
        for step in uniqueReversed(candidates) {
            let restore = await client.restore(step)
            restoreComplete = restoreComplete && restore.isComplete
            if !restore.isComplete { retained.append(step.id) }
            if step.id != failedStepID {
                emit(
                    step,
                    restore.isComplete ? .success : .degraded,
                    restore.explanation,
                    restore.diagnostics,
                    false,
                    onEvent
                )
            } else if !restore.isComplete {
                emit(
                    step,
                    .failed,
                    L10n.string("workspace.scene.restoreIncomplete", "Die Änderung und ihre Wiederherstellung brauchen Aufmerksamkeit."),
                    restore.diagnostics,
                    false,
                    onEvent
                )
            }
        }
        onEvent(.progress(1))
        onEvent(.phase(.result))
        let completion: WorkspaceSceneCompletion
        if !restoreComplete { completion = .restoreDegraded }
        else if cancelled { completion = .cancelled }
        else { completion = .rolledBack }
        return WorkspaceSceneRunReport(
            completion: completion,
            appliedStepIDs: candidates.map(\.id),
            retainedStepIDs: retained,
            hadUnsupportedSteps: unsupported
        )
    }

    func emitUnavailable(_ step: WorkspaceAutopilotStep, onEvent: EventHandler) {
        let explanation: String
        if case .unavailable(let reason) = step.availability {
            explanation = reason
        } else {
            explanation = L10n.string("workspace.scene.noChange", "Für diesen Schritt ist keine Änderung nötig.")
        }
        emit(step, .skipped, explanation, [], false, onEvent)
    }

    func emitCancellationSkipped(_ steps: [WorkspaceAutopilotStep], onEvent: EventHandler) {
        for step in unique(steps) {
            emit(
                step,
                .skipped,
                L10n.string("workspace.scene.cancelledBeforeStep", "Dieser Schritt wurde vor einer Änderung übersprungen."),
                ["pipeline=cancelledBeforeStep"],
                false,
                onEvent
            )
        }
    }

    func emit(
        _ step: WorkspaceAutopilotStep,
        _ outcome: WorkspaceAutopilotStepOutcome,
        _ explanation: String,
        _ diagnostics: [String],
        _ incrementsAttempt: Bool,
        _ onEvent: EventHandler
    ) {
        onEvent(.step(WorkspaceScenePipelineUpdate(
            stepID: step.id,
            outcome: outcome,
            explanation: explanation,
            diagnostics: step.diagnosticDetails + diagnostics,
            incrementsAttempt: incrementsAttempt
        )))
    }

    func cancelledReport(
        applied: [WorkspaceAutopilotStep],
        unsupported: Bool,
        onEvent: EventHandler
    ) -> WorkspaceSceneRunReport {
        onEvent(.phase(.result))
        return WorkspaceSceneRunReport(
            completion: .cancelled,
            appliedStepIDs: applied.map(\.id),
            retainedStepIDs: [],
            hadUnsupportedSteps: unsupported
        )
    }

    func retryReport(
        _ completion: WorkspaceSceneCompletion,
        retained: [String]
    ) -> WorkspaceSceneRunReport {
        WorkspaceSceneRunReport(
            completion: completion,
            appliedStepIDs: retained,
            retainedStepIDs: retained,
            hadUnsupportedSteps: completion == .degraded && retained.isEmpty
        )
    }

    func uniqueReversed(_ steps: [WorkspaceAutopilotStep]) -> [WorkspaceAutopilotStep] {
        var seen = Set<String>()
        return steps.reversed().filter { seen.insert($0.id).inserted }
    }

    func unique(_ steps: [WorkspaceAutopilotStep]) -> [WorkspaceAutopilotStep] {
        var seen = Set<String>()
        return steps.filter { seen.insert($0.id).inserted }
    }

    func cancellationRequested(_ callback: () -> Bool) -> Bool {
        Task.isCancelled || callback()
    }
}
