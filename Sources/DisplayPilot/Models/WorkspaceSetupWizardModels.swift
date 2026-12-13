import Foundation

enum WorkspaceSetupWizardPhaseID: String, CaseIterable, Sendable {
    case detectDisplays
    case permissions
    case hardwareScan
    case inputRouting
    case workspaceProfile
    case windowLayout
    case automations
    case ready

    var title: String {
        switch self {
        case .detectDisplays:
            L10n.string("setup.wizard.phase.displays", "Displays")
        case .permissions:
            L10n.string("setup.wizard.phase.permissions", "Rechte")
        case .hardwareScan:
            L10n.string("setup.wizard.phase.hardware", "Hardware")
        case .inputRouting:
            L10n.string("setup.wizard.phase.inputs", "Inputs")
        case .workspaceProfile:
            L10n.string("setup.wizard.phase.profile", "Profil")
        case .windowLayout:
            L10n.string("setup.wizard.phase.windows", "Fenster")
        case .automations:
            L10n.string("setup.wizard.phase.automation", "Automation")
        case .ready:
            L10n.string("setup.wizard.phase.ready", "Fertig")
        }
    }

    var systemImage: String {
        switch self {
        case .detectDisplays:
            "display.2"
        case .permissions:
            "checkmark.shield"
        case .hardwareScan:
            "waveform.path.ecg"
        case .inputRouting:
            "cable.connector"
        case .workspaceProfile:
            "rectangle.connected.to.line.below"
        case .windowLayout:
            "macwindow"
        case .automations:
            "bolt.badge.automatic"
        case .ready:
            "checkmark.seal"
        }
    }

    var readinessItemID: String? {
        switch self {
        case .detectDisplays:
            "display-detection"
        case .permissions:
            "permissions"
        case .hardwareScan:
            "hardware-scan"
        case .inputRouting:
            "input-routing"
        case .workspaceProfile:
            "workspace-profile"
        case .windowLayout:
            "window-layout"
        case .automations, .ready:
            nil
        }
    }
}

struct WorkspaceSetupWizardPhase: Identifiable, Equatable, Sendable {
    let id: WorkspaceSetupWizardPhaseID
    let title: String
    let detail: String
    let state: WorkspaceSetupReadinessState
    let systemImage: String
}

struct WorkspaceSetupWizardSummary: Equatable, Sendable {
    let phases: [WorkspaceSetupWizardPhase]
    let isMarkedCompleted: Bool

    var completedPhaseCount: Int {
        phases.filter { $0.state == .ready || $0.state == .info }.count
    }

    var progress: Double {
        guard !phases.isEmpty else {
            return 0
        }

        return Double(completedPhaseCount) / Double(phases.count)
    }

    var currentPhase: WorkspaceSetupWizardPhase? {
        phases.first { $0.state == .blocked || $0.state == .action || $0.state == .warning } ?? phases.last
    }

    var isOperationallyReady: Bool {
        phases.allSatisfy { phase in
            phase.state == .ready || phase.state == .info || phase.state == .warning
        }
    }

    var headline: String {
        if isMarkedCompleted {
            return L10n.string("setup.wizard.completed.title", "Setup abgeschlossen")
        }

        if isOperationallyReady {
            return L10n.string("setup.wizard.ready.title", "Setup einsatzbereit")
        }

        return L10n.string("setup.wizard.inProgress.title", "Setup fortsetzen")
    }
}
