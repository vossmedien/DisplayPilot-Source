import Foundation

@MainActor
extension WorkspaceAutopilotStore {
    func applyAwaitingCompletion(_ profile: WorkspaceProfile) async -> DisplayPilotActionResult {
        guard !isRunning, executionTask == nil, !Task.isCancelled else {
            return .failure(L10n.string("workspace.scene.busy", "Eine Workspace-Szene läuft bereits oder die Aktion wurde abgebrochen."))
        }
        guard start(profile), let task = executionTask, let planID = previewPlan?.id else {
            return .failure(lastError ?? L10n.string("workspace.scene.notStarted", "Die Workspace-Szene wurde nicht gestartet."))
        }
        await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            Task { @MainActor [weak self] in
                // An unrelated scene started later has a different plan identity.
                if self?.previewPlan?.id == planID { self?.cancel() }
            }
        }
        guard !Task.isCancelled, completion == .success else {
            return .failure(lastError ?? lastMessage ?? L10n.string("workspace.scene.notCompleted", "Die Workspace-Szene wurde nicht vollständig angewendet. Prüfe die Workspaces."))
        }
        return .success(lastMessage ?? profile.name)
    }
}
