import Foundation

extension WorkspaceAutopilotStore {
    func execute(_ plan: WorkspaceAutopilotPlan) async {
        let interval = DisplayPilotPerformanceTracer.begin(
            "Workspace-Scene",
            budgetMilliseconds: 3_000
        )
        defer { DisplayPilotPerformanceTracer.end(interval) }
        guard beginPipeline(plan) else {
            let message = L10n.string(
                "actions.feature.unavailable",
                "Diese Funktion ist derzeit nicht verfügbar."
            )
            for index in stepResults.indices where stepResults[index].outcome == .pending {
                stepResults[index].outcome = .failed
                stepResults[index].explanation = message
                stepResults[index].diagnosticDetails = ["recoveryPermit=deniedBeforeMutation"]
            }
            finishRejectedPipelineStart(plan)
            return
        }
        restorePlan = plan
        let runner = WorkspaceScenePipelineRunner()
        let report = await runner.run(plan, client: self, shouldCancel: { [weak self] in
            self?.cancellationRequested == true
        }) { [weak self] event in
            self?.handlePipelineEvent(event)
        }
        finishPipeline(report, plan: plan)
    }

    func retry(_ step: WorkspaceAutopilotStep) async {
        if featureRecoveryPermit.map({ WorkspaceFeatureRecoveryPolicy.isActive($0) }) != true {
            guard replaceFeatureRecoveryPermit(for: [step.operation]) else {
                lastError = L10n.string(
                    "actions.feature.unavailable",
                    "Diese Funktion ist derzeit nicht verfügbar."
                )
                executionTask = nil
                return
            }
        }
        let wasAppliedBeforeRetry = appliedStepIDs.contains(step.id)
        let preservedRecovery = beginRetryRecoveryContext()
        restorePlan = restorePlan ?? previewPlan
        isRunning = true
        lastMessage = nil
        lastError = nil
        progress = 0
        cancellationRequested = false
        isRestoringScene = false
        restoredStepIDs.remove(step.id)
        let report = await WorkspaceScenePipelineRunner().retry(step, client: self, shouldCancel: { [weak self] in
            self?.cancellationRequested == true
        }) { [weak self] event in
            self?.handlePipelineEvent(event)
        }
        let retryRecovery = recoveryContext()
        let shouldRetainStep = WorkspaceSceneRetryRetention.shouldRetain(
            wasAppliedBeforeRetry: wasAppliedBeforeRetry,
            report: report,
            stepID: step.id
        )
        let adoptsRetryBaseline = !wasAppliedBeforeRetry && shouldRetainStep
        finishRetryRecoveryContext(
            preservedRecovery,
            retry: retryRecovery,
            step: step,
            adoptsRetryBaseline: adoptsRetryBaseline
        )
        if shouldRetainStep { appliedStepIDs.insert(step.id) }
        else { appliedStepIDs.remove(step.id) }
        if !appliedStepIDs.isEmpty { restorePlan = restorePlan ?? previewPlan }
        completeRetry(report)
    }

    func beginPipeline(_ plan: WorkspaceAutopilotPlan) -> Bool {
        guard let replacementPermit = authorizedFeatureRecoveryPermit(
            for: plan.steps.filter(\.canExecute).map(\.operation)
        ) else {
            return false
        }
        WorkspaceFeatureRecoveryPolicy.revoke(featureRecoveryPermit)
        featureRecoveryPermit = replacementPermit
        isRunning = true
        lastMessage = nil
        lastError = nil
        progress = 0
        cancellationRequested = false
        isRestoringScene = false
        completion = nil
        pipelinePhase = .preflight
        undoSnapshot = captureUndoSnapshot()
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
        appliedStepIDs = []
        restoredStepIDs = []
        canUndo = false
        return true
    }

    func finishRejectedPipelineStart(_ plan: WorkspaceAutopilotPlan) {
        completion = .failed
        pipelinePhase = .result
        lastMessage = nil
        lastError = nil
        publishCompletion(.failed, profileName: plan.profileName)
        isRunning = false
        cancellationRequested = false
        isRestoringScene = false
        executionTask = nil
    }

    func handlePipelineEvent(_ event: WorkspaceScenePipelineEvent) {
        switch event {
        case .phase(let phase):
            pipelinePhase = phase
            isRestoringScene = phase == .rollback
        case .progress(let value):
            progress = min(max(value, 0), 1)
        case .step(let update):
            guard let index = stepResults.firstIndex(where: { $0.stepID == update.stepID }) else { return }
            stepResults[index].outcome = update.outcome
            stepResults[index].explanation = update.explanation
            stepResults[index].diagnosticDetails = deduplicated(update.diagnostics)
            if update.incrementsAttempt { stepResults[index].attemptCount += 1 }
        }
    }

    func finishPipeline(_ report: WorkspaceSceneRunReport, plan: WorkspaceAutopilotPlan) {
        completion = report.completion
        appliedStepIDs = Set(report.retainedStepIDs)
        canUndo = !appliedStepIDs.isEmpty && undoSnapshot != nil
        if appliedStepIDs.isEmpty {
            restorePlan = nil
            revokeFeatureRecoveryPermit()
        }
        if !report.retainedStepIDs.isEmpty,
           report.completion == .success || report.completion == .degraded {
            activateProfile(plan)
        } else if report.completion != .success && report.completion != .degraded {
            restoreActiveProfileFromSnapshot()
        }
        publishCompletion(report.completion, profileName: plan.profileName)
        isRunning = false
        cancellationRequested = false
        isRestoringScene = false
        executionTask = nil
    }

    func completeRetry(_ report: WorkspaceSceneRunReport) {
        let hasFailure = stepResults.contains { $0.outcome == .failed }
        let hasDegraded = stepResults.contains { $0.outcome == .degraded || $0.outcome == .skipped }
        switch report.completion {
        case .cancelled, .rolledBack, .restoreDegraded:
            completion = report.completion
        case .success, .degraded, .failed:
            completion = hasFailure ? .failed : (hasDegraded ? .degraded : .success)
        }
        canUndo = !appliedStepIDs.isEmpty && undoSnapshot != nil
        if appliedStepIDs.isEmpty {
            restorePlan = nil
            revokeFeatureRecoveryPermit()
        }
        publishRetryCompletion()
        pipelinePhase = .result
        isRunning = false
        cancellationRequested = false
        isRestoringScene = false
        executionTask = nil
    }

}
