import Foundation

enum DisplayPilotCommandGroup: String, CaseIterable, Sendable {
    case suggested
    case privacy
    case windows
    case displays
    case workspaces
    case clipboard
    case applications
    case files
    case applicationMenus
    case calculations
    case automations
    case settings

    var title: String {
        switch self {
        case .suggested: L10n.string("commandPalette.group.suggested", "Vorgeschlagen")
        case .privacy: L10n.string("commandPalette.group.privacy", "Datenschutz")
        case .windows: L10n.string("commandPalette.group.windows", "Fenster")
        case .displays: L10n.string("commandPalette.group.displays", "Displays")
        case .workspaces: L10n.string("commandPalette.group.workspaces", "Workspaces")
        case .clipboard: L10n.string("commandPalette.group.clipboard", "Zwischenablage")
        case .applications: L10n.string("commandPalette.group.applications", "Apps")
        case .files: L10n.string("commandPalette.group.files", "Dateien")
        case .applicationMenus: L10n.string("commandPalette.group.applicationMenus", "Menübefehle")
        case .calculations: L10n.string("commandPalette.group.calculations", "Berechnen & Umrechnen")
        case .automations: L10n.string("commandPalette.group.automations", "Automationen")
        case .settings: L10n.string("commandPalette.group.settings", "Einstellungen")
        }
    }
}

enum DisplayPilotCommandAvailability: Equatable, Sendable {
    case available
    case requiresPermission(String)
    case unavailable(String)

    var message: String? {
        switch self {
        case .available: nil
        case .requiresPermission(let message), .unavailable(let message): message
        }
    }

    var isExecutable: Bool {
        if case .unavailable = self { return false }
        return true
    }
}

struct DisplayPilotCommand: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var subtitle: String?
    var systemImage: String
    var group: DisplayPilotCommandGroup
    var keywords: [String]
    var request: DisplayPilotActionRequest
    var confirmationMessage: String?
    var providerID: String
    var availability: DisplayPilotCommandAvailability

    init(
        id: String,
        title: String,
        subtitle: String?,
        systemImage: String,
        group: DisplayPilotCommandGroup,
        keywords: [String],
        request: DisplayPilotActionRequest,
        confirmationMessage: String?,
        providerID: String = "displaypilot",
        availability: DisplayPilotCommandAvailability = .available
    ) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
        self.group = group
        self.keywords = keywords
        self.request = request
        self.confirmationMessage = confirmationMessage
        self.providerID = providerID
        self.availability = availability
    }

    var searchableText: String {
        ([title, subtitle ?? ""] + keywords).joined(separator: " ").foldedForCommandSearch
    }

    /// Only commands whose complete execution context can be rebuilt without
    /// rerunning a query are suitable for the persistent Quick Panel.
    var supportsQuickPanelPinning: Bool {
        providerID == "displaypilot"
    }
}

extension String {
    fileprivate var foldedForCommandSearch: String {
        folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
            .lowercased()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
