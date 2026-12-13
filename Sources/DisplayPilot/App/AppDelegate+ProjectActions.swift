import Foundation

extension AppDelegate {
    func showProjectWorkflowAction() -> DisplayPilotActionResult {
        ProjectWorkflowCoordinator.shared.present()
            ? .success(L10n.string("project.workflow.opened", "Projektvorlagen geöffnet."))
            : .failure(L10n.string("project.workflow.error.access", "Projektfunktionen sind in dieser Sitzung nicht verfügbar."))
    }

    func showProjectAssetsAction() -> DisplayPilotActionResult {
        ProjectAssetPanelCoordinator.shared.presentEmpty()
            ? .success(L10n.string("project.asset.opened", "Dateiablage geöffnet."))
            : .failure(L10n.string("project.asset.workflow.error.access", "Dateiaktionen sind in dieser Sitzung nicht verfügbar."))
    }

    func applyWorkspaceAction(profileID: String) -> DisplayPilotActionResult {
        guard let profile = workspaceProfileStore.profile(withID: profileID) else {
            return .failure(L10n.string("actions.workspace.notFound", "Workspace nicht gefunden."))
        }
        guard container.workspaceAutopilotStore.start(profile) else {
            container.settingsWindowController.show(section: .workspaces)
            return .failure(container.workspaceAutopilotStore.lastError ?? "Workspace benötigt eine Bestätigung.")
        }
        return .success(L10n.format("actions.workspace.applied", "%@ wird angewendet.", profile.name))
    }
}
