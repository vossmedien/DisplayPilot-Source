import Foundation

extension WorkspaceAutopilotStore {
    func cancel() {
        cancellationRequested = true
    }

    func setFeatureAccessProvider(
        _ provider: @escaping DisplayPilotFeatureRuntimeAccessProvider
    ) {
        featureAccessProvider = provider
    }

    func setFeatureMutationAccessProvider(
        _ provider: @escaping DisplayPilotFeatureRuntimeAccessProvider
    ) {
        featureMutationAccessProvider = provider
    }

    func setFeatureRecoveryAccessProvider(
        _ provider: @escaping DisplayPilotFeatureRuntimeAccessProvider
    ) {
        featureRecoveryAccessProvider = provider
    }

    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        cancel()
        executionTask?.cancel()
    }

    func resumeAfterSessionSecurity() {
        isSessionSecuritySuspended = false
    }

    @discardableResult
    func replaceFeatureRecoveryPermit(
        for operations: [WorkspaceAutopilotOperation]
    ) -> Bool {
        guard let replacement = authorizedFeatureRecoveryPermit(for: operations) else {
            return false
        }
        WorkspaceFeatureRecoveryPolicy.revoke(featureRecoveryPermit)
        featureRecoveryPermit = replacement
        return true
    }

    func authorizedFeatureRecoveryPermit(
        for operations: [WorkspaceAutopilotOperation]
    ) -> WorkspaceFeatureRecoveryPermit? {
        guard operations.allSatisfy({ operation in
            operation.requiredFeatureIDs.allSatisfy(featureAccessProvider)
                && operation.requiredMutationFeatureIDs.allSatisfy(featureMutationAccessProvider)
        }) else {
            return nil
        }
        return WorkspaceFeatureRecoveryPolicy.authorizedPermit(
            for: operations,
            featureAccessProvider: featureRecoveryAccessProvider,
            optionalFeatureAccessProvider: featureAccessProvider
        )
    }

    func revokeFeatureRecoveryPermit() {
        WorkspaceFeatureRecoveryPolicy.revoke(featureRecoveryPermit)
        featureRecoveryPermit = nil
    }

    func recoveryOperationIsCurrent(
        _ permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) -> Bool {
        guard !isSessionSecuritySuspended,
              !Task.isCancelled,
              featureRecoveryPermit?.belongs(to: permit) == true
        else { return false }
        return WorkspaceFeatureRecoveryPolicy.authorizes(
            permit,
            operation: operation,
            featureAccessProvider: featureRecoveryAccessProvider
        )
    }

    func requireRecoveryOperationIsCurrent(
        _ permit: WorkspaceFeatureRecoveryPermit,
        operation: WorkspaceAutopilotOperation
    ) throws {
        guard recoveryOperationIsCurrent(permit, operation: operation) else {
            throw CancellationError()
        }
    }

    func undo() {
        guard !isSessionSecuritySuspended, canUndo, !isRunning else { return }
        executionTask?.cancel()
        executionTask = Task { @MainActor [weak self] in
            await self?.restoreUndoSnapshot()
        }
    }

    func retry(stepID: String, confirmsRiskyAction: Bool = false) {
        guard !isSessionSecuritySuspended,
              canRetry(stepID: stepID),
              let plan = previewPlan,
              let step = plan.steps.first(where: { $0.id == stepID })
        else { return }
        guard WorkspaceSceneRetryPolicy.canRun(
            step,
            confirmsRiskyAction: confirmsRiskyAction
        ) else {
            lastError = L10n.string(
                "workspace.scene.retryRiskyRequired",
                "Bestätige diese App-Beendigung erneut, bevor du den Schritt wiederholst."
            )
            return
        }
        executionTask?.cancel()
        executionTask = Task { @MainActor [weak self] in
            await self?.retry(step)
        }
    }

    func canRetry(stepID: String) -> Bool {
        guard !isRunning,
              completion == .degraded || completion == .failed,
              let plan = previewPlan,
              let step = plan.steps.first(where: { $0.id == stepID }),
              let result = stepResults.first(where: { $0.stepID == stepID })
        else { return false }
        return result.outcome.isRetryable(stepCanExecute: step.canExecute)
    }
}
