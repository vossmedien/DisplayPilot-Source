import Foundation

extension WorkspaceSetupWizardSummary {
    static func evaluate(
        readiness: WorkspaceSetupReadinessSummary,
        automationRuleCount: Int,
        isMarkedCompleted: Bool
    ) -> WorkspaceSetupWizardSummary {
        let itemsByID = Dictionary(uniqueKeysWithValues: readiness.items.map { ($0.id, $0) })
        var phases = WorkspaceSetupWizardPhaseID.allCases.map { phaseID in
            phase(
                phaseID,
                item: phaseID.readinessItemID.flatMap { itemsByID[$0] },
                readiness: readiness,
                automationRuleCount: automationRuleCount
            )
        }

        if readiness.overallState == .ready || phases.dropLast().allSatisfy({ $0.state != .blocked && $0.state != .action }) {
            phases[phases.count - 1] = WorkspaceSetupWizardPhase(
                id: .ready,
                title: WorkspaceSetupWizardPhaseID.ready.title,
                detail: L10n.string("setup.wizard.ready.detail", "Workspace kann angewendet und im Alltag getestet werden."),
                state: .ready,
                systemImage: WorkspaceSetupWizardPhaseID.ready.systemImage
            )
        }

        return WorkspaceSetupWizardSummary(phases: phases, isMarkedCompleted: isMarkedCompleted)
    }

    static func phase(
        _ phaseID: WorkspaceSetupWizardPhaseID,
        item: WorkspaceSetupReadinessItem?,
        readiness: WorkspaceSetupReadinessSummary,
        automationRuleCount: Int
    ) -> WorkspaceSetupWizardPhase {
        if let item {
            return WorkspaceSetupWizardPhase(
                id: phaseID,
                title: phaseID.title,
                detail: item.detail,
                state: item.state,
                systemImage: phaseID.systemImage
            )
        }

        switch phaseID {
        case .automations:
            return WorkspaceSetupWizardPhase(
                id: .automations,
                title: phaseID.title,
                detail: automationRuleCount > 0
                    ? L10n.plural(
                        "setup.wizard.automation.ready",
                        count: automationRuleCount,
                        zero: "Keine Automationsvorlage vorhanden.",
                        one: "Eine Automationsvorlage vorhanden.",
                        other: "%d Automationsvorlagen vorhanden."
                    )
                    : L10n.string("setup.wizard.automation.action", "Füge Automationsvorlagen für Workspace, Wake und Cursor-Helligkeit hinzu."),
                state: automationRuleCount > 0 ? .ready : .action,
                systemImage: phaseID.systemImage
            )
        case .ready:
            return WorkspaceSetupWizardPhase(
                id: .ready,
                title: phaseID.title,
                detail: L10n.string("setup.wizard.ready.pending", "Schließe die offenen Punkte ab und markiere das Setup als fertig."),
                state: readiness.overallState == .blocked ? .blocked : .action,
                systemImage: phaseID.systemImage
            )
        default:
            return WorkspaceSetupWizardPhase(
                id: phaseID,
                title: phaseID.title,
                detail: L10n.string("setup.wizard.phase.pending", "Noch nicht geprüft."),
                state: .action,
                systemImage: phaseID.systemImage
            )
        }
    }
}
