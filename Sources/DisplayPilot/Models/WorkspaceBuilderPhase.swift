import Foundation

enum WorkspaceBuilderPhase: String, CaseIterable, Identifiable, Sendable {
    case capture
    case review
    case apply

    var id: String { rawValue }

    var number: Int {
        Self.allCases.firstIndex(of: self).map { $0 + 1 } ?? 0
    }

    var title: String {
        switch self {
        case .capture:
            L10n.string("workspace.builder.step.capture", "Aktuelles Setup erfassen")
        case .review:
            L10n.string("workspace.builder.step.review", "Verhalten prüfen")
        case .apply:
            L10n.string("workspace.builder.step.apply", "Anwenden oder automatisieren")
        }
    }

    var detail: String {
        switch self {
        case .capture:
            L10n.string(
                "workspace.builder.phase.capture.detail",
                "Speichere zuerst den aktuellen Arbeitsplatz oder übernimm einzelne Bereiche gezielt."
            )
        case .review:
            L10n.string(
                "workspace.builder.phase.review.detail",
                "Entscheide, welche Bereiche dieses Workspace-Profil beim Anwenden tatsächlich verändert."
            )
        case .apply:
            L10n.string(
                "workspace.builder.phase.apply.detail",
                "Teste den Workspace manuell oder lege passende Automationen für wiederkehrende Situationen an."
            )
        }
    }

    var systemImage: String {
        switch self {
        case .capture:
            "square.and.arrow.down"
        case .review:
            "checklist"
        case .apply:
            "play.circle"
        }
    }
}
