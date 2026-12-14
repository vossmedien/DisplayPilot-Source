import Foundation

extension AutomationStore {
    var activeCommandExecutionCount: Int { commandTasksByID.count }

    func suspendForRuntimeAccess() {
        automationRunGeneration &+= 1
        pendingRuns.removeAll()
        currentRuleIDs.removeAll()
        activeAutomationRunTask?.cancel()
        activeAutomationRunTask = nil
        isRunning = false
        let tasks = Array(commandTasksByID.values)
        commandTasksByID.removeAll()
        tasks.forEach { $0.cancel() }
    }

    @discardableResult
    func runAutomationCommand(
        _ command: AutomationCommand,
        context: AutomationContext
    ) throws -> Task<Bool, Never> {
        guard advancedModeEnabled else {
            throw AutomationError.advancedModeRequired
        }
        let request = try AutomationCommandPolicy.executionRequest(for: command)
        let executionID = UUID()
        let task = Task(priority: .utility) { @MainActor [weak self] in
            guard let self else { return false }
            return await self.executeCommand(
                request,
                executionID: executionID,
                context: context
            )
        }
        commandTasksByID[executionID] = task
        return task
    }

    func runAutomationCommandAwaitingCompletion(
        _ command: AutomationCommand,
        context: AutomationContext
    ) async throws {
        try Task.checkCancellation()
        let task = try runAutomationCommand(command, context: context)
        let success = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        try Task.checkCancellation()
        guard success else {
            throw AutomationError.actionFailed(L10n.string(
                "process.diagnostics.failed",
                "Befehlsaktion fehlgeschlagen; private Details wurden nicht exportiert."
            ))
        }
    }

    private func executeCommand(
        _ request: ProcessExecutionRequest,
        executionID: UUID,
        context: AutomationContext
    ) async -> Bool {
        defer { commandTasksByID.removeValue(forKey: executionID) }
        guard commandExecutionIsAllowed(executionID, context: context) else { return false }

        do {
            try Task.checkCancellation()
            let result = try await context.processRunner.run(request)
            try Task.checkCancellation()
            guard commandExecutionIsAllowed(executionID, context: context) else { return false }
            guard result.succeeded else { throw ProcessRunnerError.nonZeroExit(result) }
            DiagnosticsEventStore.shared.recordInfo(
                source: "Automation",
                message: L10n.string("automation.command.completed", "Befehlsaktion abgeschlossen.")
            )
            return true
        } catch {
            guard commandExecutionIsAllowed(executionID, context: context),
                  !Task.isCancelled
            else { return false }
            reportCommandFailure(error)
            return false
        }
    }

    private func commandExecutionIsAllowed(
        _ executionID: UUID,
        context: AutomationContext
    ) -> Bool {
        commandTasksByID[executionID] != nil
            && advancedModeEnabled
            && context.featureAccessProvider(.automation)
    }

    private func reportCommandFailure(_ error: any Error) {
        let message = error.localizedDescription
        lastError = message
        lastMessage = nil
        let diagnosticsMessage = (error as? ProcessRunnerError)?.diagnosticsDescription ?? L10n.string(
            "process.diagnostics.failed",
            "Befehlsaktion fehlgeschlagen; private Details wurden nicht exportiert."
        )
        DiagnosticsEventStore.shared.recordError(source: "Automation", message: diagnosticsMessage)
        LocalHealthMetricsStore.shared.increment(.automationCommandFailures)
        DisplayPilotLog.automation.error(
            "Automation command failed: \(message, privacy: .private(mask: .hash))"
        )
    }
}
