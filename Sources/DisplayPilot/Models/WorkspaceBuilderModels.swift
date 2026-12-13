import Foundation

enum WorkspaceBuilderGroup: String, CaseIterable, Identifiable, Sendable {
    case displays
    case inputs
    case scaling
    case brightness
    case power
    case windows
    case windowSwitcher
    case alwaysAwake
    case automation

    var id: String { rawValue }

    var stepNumber: Int {
        Self.allCases.firstIndex(of: self).map { $0 + 1 } ?? 0
    }

    var title: String {
        switch self {
        case .displays:
            L10n.string("workspace.builder.group.displays", "Displays")
        case .inputs:
            L10n.string("workspace.builder.group.inputs", "Inputs")
        case .scaling:
            L10n.string("workspace.builder.group.scaling", "Skalierung")
        case .brightness:
            L10n.string("workspace.builder.group.brightness", "Helligkeit")
        case .power:
            L10n.string("workspace.builder.group.power", "Monitor-Power")
        case .windows:
            L10n.string("workspace.builder.group.windows", "Fenster")
        case .windowSwitcher:
            L10n.string("workspace.builder.group.switcher", "Fensterwechsler")
        case .alwaysAwake:
            L10n.string("workspace.builder.group.awake", "Wachhalten")
        case .automation:
            L10n.string("workspace.builder.group.automation", "Automation")
        }
    }

    var detail: String {
        switch self {
        case .displays:
            L10n.string("workspace.builder.group.displays.detail", "Speichert, welche Displays aktiv genutzt werden.")
        case .inputs:
            L10n.string("workspace.builder.group.inputs.detail", "Schaltet Monitore auf gespeicherte Eingänge.")
        case .scaling:
            L10n.string("workspace.builder.group.scaling.detail", "Wendet Skalierung und Auflösung pro Display an.")
        case .brightness:
            L10n.string("workspace.builder.group.brightness.detail", "Setzt gespeicherte Helligkeit pro Display.")
        case .power:
            L10n.string("workspace.builder.group.power.detail", "Steuert unterstützte Monitor-Power-Zustände.")
        case .windows:
            L10n.string("workspace.builder.group.windows.detail", "Stellt gespeicherte Fensterpositionen wieder her.")
        case .windowSwitcher:
            L10n.string("workspace.builder.group.switcher.detail", "Setzt Display-, Space- und Shortcut-Bereich des Fensterwechslers.")
        case .alwaysAwake:
            L10n.string("workspace.builder.group.awake.detail", "Aktiviert oder beendet Wachhalten beim Anwenden.")
        case .automation:
            L10n.string("workspace.builder.group.automation.detail", "Verknüpft Regeln für automatische Workspace-Wechsel.")
        }
    }

    var systemImage: String {
        switch self {
        case .displays:
            "display.2"
        case .inputs:
            "cable.connector"
        case .scaling:
            "slider.horizontal.3"
        case .brightness:
            "sun.max"
        case .power:
            "power"
        case .windows:
            "rectangle.on.rectangle"
        case .windowSwitcher:
            "switch.2"
        case .alwaysAwake:
            "cup.and.saucer"
        case .automation:
            "bolt.badge.automatic"
        }
    }
}

struct WorkspaceBuilderProfileSummary: Equatable, Sendable {
    let changedGroups: [WorkspaceBuilderGroup]

    var totalGroupCount: Int {
        WorkspaceBuilderGroup.allCases.count
    }

    var changedGroupCount: Int {
        changedGroups.count
    }

    var completionFraction: Double {
        guard totalGroupCount > 0 else {
            return 0
        }

        return Double(changedGroupCount) / Double(totalGroupCount)
    }

    var isCompleteEnoughToApply: Bool {
        changedGroupCount > 0
    }

    var readinessTitle: String {
        isCompleteEnoughToApply
            ? L10n.string("workspace.builder.status.ready", "Bereit")
            : L10n.string("workspace.builder.status.empty", "Noch leer")
    }

    var statusTitle: String {
        guard isCompleteEnoughToApply else {
            return L10n.string("workspace.builder.status.empty", "Noch leer")
        }

        return L10n.plural(
            "workspace.builder.status.configured",
            count: changedGroupCount,
            zero: "Keine Bereiche",
            one: "Ein Bereich",
            other: "%d Bereiche"
        )
    }

    var completionTitle: String {
        L10n.format(
            "workspace.builder.status.completion",
            "%d von %d Bereichen",
            changedGroupCount,
            totalGroupCount
        )
    }

    var changeSummary: String {
        guard !changedGroups.isEmpty else {
            return L10n.string("workspace.builder.summary.empty", "Ändert beim Anwenden noch nichts.")
        }

        return changedGroups.map(\.title).joined(separator: ", ")
    }

    func visibleGroups(limit: Int = 3) -> [WorkspaceBuilderGroup] {
        Array(changedGroups.prefix(max(limit, 0)))
    }

    func hiddenGroupCount(after limit: Int = 3) -> Int {
        max(changedGroups.count - max(limit, 0), 0)
    }

    init(profile: WorkspaceProfile) {
        var groups: [WorkspaceBuilderGroup] = []
        if profile.displayPresetID != nil { groups.append(.displays) }
        if profile.inputRouteProfileID != nil { groups.append(.inputs) }
        if !profile.scalingOptionIDByDisplayID.isEmpty { groups.append(.scaling) }
        if !profile.brightnessByDisplayID.isEmpty { groups.append(.brightness) }
        if !profile.powerStateByDisplayID.isEmpty { groups.append(.power) }
        if profile.windowLayoutSnapshotID != nil { groups.append(.windows) }
        if profile.windowSwitcherScope != nil { groups.append(.windowSwitcher) }
        if profile.alwaysAwakeEnabled != nil { groups.append(.alwaysAwake) }
        if !profile.automationRuleIDs.isEmpty { groups.append(.automation) }
        self.changedGroups = groups
    }
}
