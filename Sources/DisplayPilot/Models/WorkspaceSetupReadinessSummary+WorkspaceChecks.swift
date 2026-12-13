import Foundation

extension WorkspaceSetupReadinessSummary {
    static func profileItem(workspaceProfileCount: Int) -> WorkspaceSetupReadinessItem {
        if workspaceProfileCount > 1 {
            return WorkspaceSetupReadinessItem(
                id: "workspace-profile",
                title: L10n.string("workspace.setup.readiness.profile.title", "Workspace-Profil"),
                detail: L10n.plural(
                    "workspace.setup.readiness.profile.ready",
                    count: workspaceProfileCount,
                    zero: "Keine Profile vorhanden.",
                    one: "Ein Profil vorhanden.",
                    other: "%d Profile vorhanden."
                ),
                state: .ready,
                systemImage: "rectangle.connected.to.line.below"
            )
        }

        return WorkspaceSetupReadinessItem(
            id: "workspace-profile",
            title: L10n.string("workspace.setup.readiness.profile.title", "Workspace-Profil"),
            detail: L10n.string("workspace.setup.readiness.profile.action", "Lege für diesen Arbeitsplatz ein eigenes Profil an."),
            state: .action,
            systemImage: "rectangle.connected.to.line.below"
        )
    }

    static func windowLayoutItem(
        permissionItems: [PermissionItem],
        windowLayoutCount: Int
    ) -> WorkspaceSetupReadinessItem {
        let hasAccessibility = permissionItems.first { $0.kind == .accessibility }?.isGranted == true
        if !hasAccessibility {
            return WorkspaceSetupReadinessItem(
                id: "window-layout",
                title: L10n.string("workspace.setup.readiness.windows.title", "Fensterlayouts"),
                detail: L10n.string("workspace.setup.readiness.windows.permission", "Bedienungshilfen erlauben, damit Fenster holen und Zurückschicken funktionieren."),
                state: .action,
                systemImage: "macwindow"
            )
        }

        if windowLayoutCount > 0 {
            return WorkspaceSetupReadinessItem(
                id: "window-layout",
                title: L10n.string("workspace.setup.readiness.windows.title", "Fensterlayouts"),
                detail: L10n.plural(
                    "workspace.setup.readiness.windows.ready",
                    count: windowLayoutCount,
                    zero: "Kein Fensterlayout gespeichert.",
                    one: "Ein Fensterlayout gespeichert.",
                    other: "%d Fensterlayouts gespeichert."
                ),
                state: .ready,
                systemImage: "macwindow"
            )
        }

        return WorkspaceSetupReadinessItem(
            id: "window-layout",
            title: L10n.string("workspace.setup.readiness.windows.title", "Fensterlayouts"),
            detail: L10n.string("workspace.setup.readiness.windows.optional", "Optional ein Layout speichern, wenn Fenster nach Monitorwechsel zurück sollen."),
            state: .info,
            systemImage: "macwindow"
        )
    }

    static func qaMatrixItem() -> WorkspaceSetupReadinessItem {
        WorkspaceSetupReadinessItem(
            id: "hardware-qa-matrix",
            title: L10n.string("workspace.setup.readiness.qa.title", "Hardware-QA"),
            detail: L10n.string("workspace.setup.readiness.qa.detail", "Matrix in docs/HARDWARE_QA_MATRIX.md: MacBook, 1 Monitor, 3 Monitore, Sleep/Wake, Kabel, Inputs, Fenster-Restore."),
            state: .info,
            systemImage: "checklist"
        )
    }
}
