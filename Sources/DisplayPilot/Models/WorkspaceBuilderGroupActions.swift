import Foundation

struct WorkspaceBuilderGroupActionLabels: Equatable, Sendable {
    let selectionTitle: String?
    let captureTitle: String
    let captureHelp: String
}

extension WorkspaceBuilderGroup {
    var actionLabels: WorkspaceBuilderGroupActionLabels {
        WorkspaceBuilderGroupActionLabels(
            selectionTitle: selectionTitle,
            captureTitle: captureTitle,
            captureHelp: captureHelp
        )
    }

    private var selectionTitle: String? {
        switch self {
        case .displays:
            L10n.string("workspace.builder.group.displays.select", "Display-Layout auswählen")
        case .inputs:
            L10n.string("workspace.builder.group.inputs.select", "Input-Route auswählen")
        case .windows:
            L10n.string("workspace.builder.group.windows.select", "Fensterlayout auswählen")
        case .alwaysAwake:
            L10n.string("workspace.builder.group.awake.select", "Wachhalten setzen auf")
        case .windowSwitcher:
            L10n.string("workspace.builder.group.switcher.select", "Fensterwechsler-Bereich")
        case .scaling, .brightness, .power, .automation:
            nil
        }
    }

    private var captureTitle: String {
        switch self {
        case .displays:
            L10n.string("workspace.builder.group.displays.capture", "Aktuelles Display-Layout übernehmen")
        case .inputs:
            L10n.string("workspace.builder.group.inputs.capture", "Aktuelle Inputs übernehmen")
        case .scaling:
            L10n.string("workspace.builder.group.scaling.capture", "Aktuelle Skalierung übernehmen")
        case .brightness:
            L10n.string("workspace.builder.group.brightness.capture", "Aktuelle Helligkeit übernehmen")
        case .power:
            L10n.string("workspace.builder.group.power.capture", "Aktuellen Power-Zustand übernehmen")
        case .windows:
            L10n.string("workspace.builder.group.windows.capture", "Aktuelles Fensterlayout speichern")
        case .windowSwitcher:
            L10n.string("workspace.builder.group.switcher.capture", "Aktuellen Fensterwechsler-Bereich übernehmen")
        case .alwaysAwake:
            L10n.string("workspace.builder.group.awake.capture", "Aktuellen Wachhalten-Zustand übernehmen")
        case .automation:
            L10n.string("workspace.builder.group.automation.capture", "Automationsvorlagen anlegen")
        }
    }

    private var captureHelp: String {
        L10n.format(
            "workspace.builder.group.captureHelp",
            "Speichert den aktuellen Zustand für %@ im ausgewählten Workspace.",
            title
        )
    }
}
