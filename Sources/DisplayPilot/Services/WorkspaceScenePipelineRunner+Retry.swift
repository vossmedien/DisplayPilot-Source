import Foundation

@MainActor
extension WorkspaceScenePipelineRunner {
    func retry(
        _ step: WorkspaceAutopilotStep,
        client: any WorkspaceScenePipelineClient,
        shouldCancel: @escaping () -> Bool = { false },
        onEvent: EventHandler
    ) async -> WorkspaceSceneRunReport {
        onEvent(.phase(.retry))
        guard !cancellationRequested(shouldCancel) else {
            return cancelledReport(applied: [], unsupported: false, onEvent: onEvent)
        }
        let decision = await client.preflight(step)
        guard !cancellationRequested(shouldCancel) else {
            return cancelledReport(applied: [], unsupported: false, onEvent: onEvent)
        }
        switch decision {
        case .ready:
            break
        case .unsupported(let explanation, let diagnostics):
            emit(step, .skipped, explanation, diagnostics, false, onEvent)
            onEvent(.phase(.result))
            return retryReport(.degraded, retained: [])
        case .denied(let explanation, let diagnostics):
            emit(step, .failed, explanation, diagnostics, false, onEvent)
            onEvent(.phase(.result))
            return retryReport(.failed, retained: [])
        }

        emit(step, .running, step.explanation, [], true, onEvent)
        do {
            _ = try await client.apply(step)
            guard !cancellationRequested(shouldCancel) else {
                return await rollbackRetry(step, cancelled: true, client: client, onEvent: onEvent)
            }
            let verification = await client.verify(step)
            guard !cancellationRequested(shouldCancel) else {
                return await rollbackRetry(step, cancelled: true, client: client, onEvent: onEvent)
            }
            emit(step, verification.outcome, verification.explanation, verification.diagnostics, false, onEvent)
            onEvent(.progress(1))
            onEvent(.phase(.result))
            return retryReport(
                verification.outcome == .success ? .success : .degraded,
                retained: [step.id]
            )
        } catch is CancellationError {
            return await rollbackRetry(step, cancelled: true, client: client, onEvent: onEvent)
        } catch {
            let detail = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            emit(
                step, .failed,
                L10n.string("workspace.scene.retryFailed", "Der gezielte Versuch ist fehlgeschlagen."),
                ["retryError=\(detail)"], false, onEvent
            )
            return await rollbackRetry(step, cancelled: false, client: client, onEvent: onEvent)
        }
    }

    private func rollbackRetry(
        _ step: WorkspaceAutopilotStep,
        cancelled: Bool,
        client: any WorkspaceScenePipelineClient,
        onEvent: EventHandler
    ) async -> WorkspaceSceneRunReport {
        await rollbackAfterInterruption(
            candidates: [step], failedStepID: cancelled ? nil : step.id,
            cancelled: cancelled, unsupported: false, client: client, onEvent: onEvent
        )
    }
}
