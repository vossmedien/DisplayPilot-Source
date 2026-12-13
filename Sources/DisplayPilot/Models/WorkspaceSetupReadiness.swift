import Foundation

enum WorkspaceSetupReadinessState: String, Codable, Sendable {
    case ready
    case action
    case warning
    case blocked
    case info

    var title: String {
        switch self {
        case .ready:
            L10n.string("workspace.setup.readiness.ready", "Bereit")
        case .action:
            L10n.string("workspace.setup.readiness.action", "Aktion nötig")
        case .warning:
            L10n.string("workspace.setup.readiness.warning", "Prüfen")
        case .blocked:
            L10n.string("workspace.setup.readiness.blocked", "Blockiert")
        case .info:
            L10n.string("workspace.setup.readiness.info", "Info")
        }
    }
}

struct WorkspaceSetupReadinessItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let detail: String
    let state: WorkspaceSetupReadinessState
    let systemImage: String
}

struct WorkspaceSetupReadinessSummary: Equatable, Sendable {
    let items: [WorkspaceSetupReadinessItem]

    var overallState: WorkspaceSetupReadinessState {
        if items.contains(where: { $0.state == .blocked }) {
            return .blocked
        }
        if items.contains(where: { $0.state == .action }) {
            return .action
        }
        if items.contains(where: { $0.state == .warning }) {
            return .warning
        }
        if items.contains(where: { $0.state == .ready }) {
            return .ready
        }

        return .info
    }

    var actionItemCount: Int {
        items.filter { $0.state == .action || $0.state == .blocked }.count
    }
}
