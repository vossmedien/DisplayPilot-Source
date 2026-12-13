import Foundation

enum WorkspaceSceneCopy {
    static func count(
        _ key: String,
        value: Int,
        one: String,
        other: String
    ) -> String {
        let suffix = value == 1 ? "one" : "other"
        return L10n.format("\(key).\(suffix)", value == 1 ? one : other, value)
    }
}

extension WorkspaceScenePipelinePhase {
    var title: String {
        switch self {
        case .preflight: L10n.string("workspace.scene.phase.preflight", "Vorprüfung")
        case .plan: L10n.string("workspace.scene.phase.plan", "Plan")
        case .apply: L10n.string("workspace.scene.phase.apply", "Anwenden")
        case .verify: L10n.string("workspace.scene.phase.verify", "Prüfen")
        case .retry: L10n.string("workspace.scene.phase.retry", "Gezielt erneut")
        case .rollback: L10n.string("workspace.scene.phase.rollback", "Wiederherstellen")
        case .result: L10n.string("workspace.scene.phase.result", "Ergebnis")
        }
    }
}

extension WorkspaceAutopilotStepOutcome {
    var title: String {
        switch self {
        case .pending: L10n.string("workspace.scene.state.pending", "Ausstehend")
        case .running: L10n.string("workspace.scene.state.running", "Läuft")
        case .success: L10n.string("workspace.scene.state.success", "Bestätigt")
        case .degraded: L10n.string("workspace.scene.state.degraded", "Mit Hinweis")
        case .skipped: L10n.string("workspace.scene.state.skipped", "Übersprungen")
        case .failed: L10n.string("workspace.scene.state.failed", "Fehlgeschlagen")
        }
    }

    var systemImage: String {
        switch self {
        case .pending: "circle"
        case .running: "clock.arrow.circlepath"
        case .success: "checkmark.circle.fill"
        case .degraded: "exclamationmark.circle.fill"
        case .skipped: "minus.circle"
        case .failed: "xmark.circle.fill"
        }
    }
}

extension WorkspaceSceneCompletion {
    var title: String {
        switch self {
        case .success: L10n.string("workspace.scene.completion.success", "Szene bestätigt")
        case .degraded: L10n.string("workspace.scene.completion.degraded", "Szene mit Hinweisen")
        case .failed: L10n.string("workspace.scene.completion.failed", "Sicher gestoppt")
        case .cancelled: L10n.string("workspace.scene.completion.cancelled", "Abgebrochen")
        case .rolledBack: L10n.string("workspace.scene.completion.rolledBack", "Wiederhergestellt")
        case .restoreDegraded: L10n.string("workspace.scene.completion.restoreDegraded", "Wiederherstellung prüfen")
        }
    }
}
