import Foundation

extension WorkspaceAutopilotStore {
    func publishRetryCompletion() {
        lastMessage = nil
        lastError = nil
        switch completion {
        case .success:
            lastMessage = copy("result.retrySuccess", "Der gezielte Versuch wurde angewendet und bestätigt.")
        case .degraded:
            lastMessage = copy("result.retryDegraded", "Der gezielte Versuch ist beendet; mindestens ein Schritt braucht weiter Aufmerksamkeit.")
        case .failed:
            lastError = copy("result.retryFailed", "Der gezielte Versuch ist fehlgeschlagen; andere Schritte wurden nicht wiederholt.")
        case .restoreDegraded:
            lastError = L10n.string("workspace.scene.result.restoreDegraded", "Mindestens eine Wiederherstellung braucht Aufmerksamkeit. Öffne die Diagnose.")
        case .cancelled:
            lastMessage = L10n.string("workspace.scene.result.cancelled", "Die Anwendung wurde abgebrochen und Änderungen wurden zurückgenommen.")
        case .rolledBack:
            lastMessage = L10n.string("workspace.scene.result.rolledBack", "Änderungen wurden sicher zurückgenommen.")
        case .none:
            break
        }
        workspaceProfileStore.lastMessage = lastMessage
        workspaceProfileStore.lastError = lastError
    }

    func activateProfile(_ plan: WorkspaceAutopilotPlan) {
        workspaceProfileStore.activeProfileID = plan.profileID
        workspaceProfileStore.selectedProfileID = plan.profileID
        workspaceProfileStore.persist()
        workspaceProfileStore.onProfileApplied?(plan.profileID)
    }

    func restoreActiveProfileFromSnapshot() {
        workspaceProfileStore.activeProfileID = undoSnapshot?.activeProfileID
        workspaceProfileStore.persist()
    }

    func publishCompletion(_ value: WorkspaceSceneCompletion, profileName: String) {
        switch value {
        case .success:
            lastMessage = L10n.format("workspace.scene.result.success", "%@ wurde angewendet und geprüft.", profileName)
        case .degraded:
            lastMessage = L10n.format("workspace.scene.result.degraded", "%@ wurde mit Hinweisen angewendet. Prüfe die markierten Schritte.", profileName)
        case .failed:
            lastError = L10n.string("workspace.scene.result.preflightFailed", "Die Szene wurde vor Änderungen sicher gestoppt.")
        case .cancelled:
            lastMessage = L10n.string("workspace.scene.result.cancelled", "Die Anwendung wurde abgebrochen und Änderungen wurden zurückgenommen.")
        case .rolledBack:
            lastMessage = L10n.string("workspace.scene.result.rolledBack", "Änderungen wurden sicher zurückgenommen.")
        case .restoreDegraded:
            lastError = L10n.string("workspace.scene.result.restoreDegraded", "Mindestens eine Wiederherstellung braucht Aufmerksamkeit. Öffne die Diagnose.")
        }
        workspaceProfileStore.lastMessage = lastMessage
        workspaceProfileStore.lastError = lastError
    }

    func deduplicated(_ values: [String]) -> [String] {
        var seen = Set<String>()
        return values.filter { seen.insert($0).inserted }
    }
}
