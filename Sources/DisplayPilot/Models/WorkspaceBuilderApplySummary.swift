import Foundation

struct WorkspaceBuilderApplySummary: Equatable, Sendable {
    enum State: Equatable, Sendable {
        case ready
        case empty
    }

    let state: State
    let title: String
    let detail: String
    let changedGroups: [WorkspaceBuilderGroup]

    var canApply: Bool {
        state == .ready
    }

    init(profile: WorkspaceProfile) {
        let profileSummary = WorkspaceBuilderProfileSummary(profile: profile)
        changedGroups = profileSummary.changedGroups

        if profileSummary.isCompleteEnoughToApply {
            state = .ready
            title = L10n.string("workspace.builder.apply.ready.title", "Bereit zum Anwenden")
            detail = L10n.format(
                "workspace.builder.apply.ready.detail",
                "Dieser Workspace ändert %@.",
                profileSummary.changeSummary
            )
        } else {
            state = .empty
            title = L10n.string("workspace.builder.apply.empty.title", "Noch nichts zum Anwenden")
            detail = L10n.string(
                "workspace.builder.apply.empty.detail",
                "Übernimm zuerst aktuelle Zustände oder aktiviere mindestens einen Bereich im Schritt Verhalten prüfen."
            )
        }
    }
}
