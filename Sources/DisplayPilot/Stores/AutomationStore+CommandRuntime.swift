import Foundation

extension AutomationStore {
    var activeCommandExecutionCount: Int { commandTasksByID.count }

    func suspendForRuntimeAccess() {
        let tasks = Array(commandTasksByID.values)
        commandTasksByID.removeAll()
        tasks.forEach { $0.cancel() }
    }

    func runAutomationCommand(
        _ command: AutomationCommand,
        context: AutomationContext
    ) throws {
        guard advancedModeEnabled else {
            throw AutomationError.advancedModeRequired
        }
        let request = try AutomationCommandPolicy.executionRequest(for: command)
        let executionID = UUID()
        let task = Task(priority: .utility) { @MainActor [weak self] in
            guard let self else { return }
            await self.executeCommand(
                request,
                executionID: executionID,
                context: context
            )
        }
        commandTasksByID[executionID] = task
    }

    private func executeCommand(
        _ request: ProcessExecutionRequest,
        executionID: UUID,
        context: AutomationContext
    ) async {
        defer { commandTasksByID.removeValue(forKey: executionID) }
        guard commandExecutionIsAllowed(executionID, context: context) else { return }

        do {
            try Task.checkCancellation()
            let result = try await context.processRunner.run(request)
            try Task.checkCancellation()
            guard commandExecutionIsAllowed(executionID, context: context) else { return }
            guard result.succeeded else { throw ProcessRunnerError.nonZeroExit(result) }
            DiagnosticsEventStore.shared.recordInfo(
                source: "Automation",
                message: L10n.string("automation.command.completed", "Befehlsaktion abgeschlossen.")
            )
        } catch {
            guard commandExecutionIsAllowed(executionID, context: context),
                  !Task.isCancelled
            else { return }
            reportCommandFailure(error)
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
