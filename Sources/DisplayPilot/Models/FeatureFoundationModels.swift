import Foundation

struct DisplayPilotFeatureID: RawRepresentable, Codable, Equatable, Hashable, Identifiable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    var id: String { rawValue }
}
extension DisplayPilotFeatureID {
    static let displayControl = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.display-control")
    static let extendedResolutions = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.display.extended-resolutions")
    static let inputProfiles = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.input-profiles")
    static let displayPower = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.display-power")
    static let workspaces = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.workspaces")
    static let workspaceAutopilot = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.workspace-autopilot")
    static let windowLayouts = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window-layouts")
    static let automation = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.automation")
    static let clipboardHistory = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard")
    static let clipboardShelf = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.shelf")
    static let clipboardSequentialPaste = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.sequential-paste")
    static let clipboardHygiene = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.hygiene")
    static let clipboardCleanURL = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.clean-url")
    static let clipboardOCR = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.ocr")
    static let clipboardTextExpansion = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.text-expansion")
    static let clipboardSync = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.sync")
    static let clipboardCategorization = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.categorization")
    static let clipboardMCP = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.mcp")
    static let clipboardSmartPaste = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.smart-paste")
    static let clipboardCustomScripts = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.clipboard.custom-scripts")
    static let adaptiveDisplay = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.adaptive-display")
    static let commandPalette = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.command-palette")
    static let focusedMediaKeys = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.focused-media-keys")
    static let launchAtLogin = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.launch-at-login")
    static let localNetworkControl = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.local-network-control")
    static let windowFocusAutomation = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window-focus-automation")
    static let windowManagement = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window-management")
    static let windowSnapHUD = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window.snap-hud")
    static let windowDragSnap = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window.drag-snap")
    static let windowTitleBarActions = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window.titlebar-actions")
    static let windowShake = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window.shake")
    static let windowTabGroups = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window-tab-groups")
    static let windowSwitcher = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.window-switcher")
    static let menuBarControl = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.menu-bar-control")
    static let privacyGuard = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.privacy-guard")
    static let quickPanel = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.quick-panel")
    static let systemHealth = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.system-health")
    static let alwaysAwake = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.always-awake")
    static let focusedBrightnessKeys = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.focused-brightness-keys")
    static let focusedVolumeKeys = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.focused-volume-keys")
    static let appVolume = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.app-volume")
    static let multiOutputAudio = DisplayPilotFeatureID(rawValue: "de.vossmedien.displaypilot.multi-output-audio")

    static func extensionFeature(_ extensionID: DisplayPilotExtensionID) -> DisplayPilotFeatureID {
        DisplayPilotFeatureID(rawValue: extensionID.rawValue)
    }
}

enum DisplayPilotProductTier: Int, CaseIterable, Codable, Comparable, Sendable {
    case free = 0
    case pro = 1
    case managedFull = 2

    static func < (lhs: DisplayPilotProductTier, rhs: DisplayPilotProductTier) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var title: String {
        switch self {
        case .free: "Free"
        case .pro: "Pro"
        case .managedFull: L10n.string("feature.tier.managedFull", "Vollzugang")
        }
    }

    var systemImage: String {
        switch self {
        case .free: "checkmark.seal"
        case .pro: "sparkles"
        case .managedFull: "checkmark.seal.fill"
        }
    }
}

enum DisplayPilotFeatureAccessState: Equatable, Sendable {
    case included
    case requiresTier(DisplayPilotProductTier)

    var isAllowed: Bool {
        if case .included = self { return true }
        return false
    }
}

enum DisplayPilotFeatureAccessPolicy {
    static func state(
        for descriptor: DisplayPilotFeatureDescriptor,
        currentTier: DisplayPilotProductTier,
        enforcesTierGates: Bool
    ) -> DisplayPilotFeatureAccessState {
        guard enforcesTierGates, currentTier < descriptor.minimumTier else { return .included }
        return .requiresTier(descriptor.minimumTier)
    }
}

enum DisplayPilotFeatureCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case displays
    case productivity
    case automation
    case clipboard
    case windows
    case capture
    case design
    case system

    var id: String { rawValue }

    var title: String {
        switch self {
        case .displays: L10n.string("feature.category.displays", "Displays")
        case .productivity: L10n.string("feature.category.productivity", "Produktivität")
        case .automation: L10n.string("feature.category.automation", "Automation")
        case .clipboard: L10n.string("feature.category.clipboard", "Zwischenablage")
        case .windows: L10n.string("feature.category.windows", "Fenster")
        case .capture: L10n.string("feature.category.capture", "Aufnahme")
        case .design: L10n.string("feature.category.design", "Design")
        case .system: L10n.string("feature.category.system", "System")
        }
    }
}

enum DisplayPilotFeatureEnergyProfile: String, CaseIterable, Codable, Sendable {
    case onDemand
    case eventDriven
    case periodic
    case captureOrExport

    var title: String {
        switch self {
        case .onDemand: L10n.string("feature.energy.onDemand", "Nur bei Benutzung")
        case .eventDriven: L10n.string("feature.energy.eventDriven", "Ereignisgesteuert")
        case .periodic: L10n.string("feature.energy.periodic", "Regelmäßige Prüfung")
        case .captureOrExport: L10n.string("feature.energy.capture", "Aufnahme oder Export")
        }
    }

    var systemImage: String {
        switch self {
        case .onDemand: "bolt.slash"
        case .eventDriven: "wave.3.right"
        case .periodic: "clock.arrow.circlepath"
        case .captureOrExport: "record.circle"
        }
    }
}

enum DisplayPilotFeatureRuntimeResource: String, CaseIterable, Codable, Hashable, Sendable {
    case timerOrPolling
    case globalHotKey
    case eventTap
    case accessibilityObserver
    case screenCapture
    case audioCapture
    case cameraCapture
    case fileSystemObservation
    case networkConnection
    case systemEventObservation
    case backgroundJob
    case powerAssertion

    var title: String {
        switch self {
        case .timerOrPolling: L10n.string("feature.resource.polling", "Timer oder Prüfung")
        case .globalHotKey: L10n.string("feature.resource.hotKey", "Globaler Shortcut")
        case .eventTap: L10n.string("feature.resource.eventTap", "Eingabe-Ereignisse")
        case .accessibilityObserver: L10n.string("feature.resource.accessibility", "Bedienungshilfen-Beobachtung")
        case .screenCapture: L10n.string("feature.resource.screenCapture", "Bildschirmaufnahme")
        case .audioCapture: L10n.string("feature.resource.audioCapture", "Audioaufnahme")
        case .cameraCapture: L10n.string("feature.resource.cameraCapture", "Kameraaufnahme")
        case .fileSystemObservation: L10n.string("feature.resource.files", "Dateisystem-Beobachtung")
        case .networkConnection: L10n.string("feature.resource.network", "Netzwerkverbindung")
        case .systemEventObservation: L10n.string("feature.resource.systemEvents", "Systemereignisse")
        case .backgroundJob: L10n.string("feature.resource.background", "Hintergrundjob")
        case .powerAssertion: L10n.string("feature.resource.powerAssertion", "Schlafverhinderung")
        }
    }
}

enum DisplayPilotFeaturePermissionScope: String, Codable, Sendable {
    case required
    case optional
    case operationScoped

    var title: String {
        switch self {
        case .required: L10n.string("feature.permission.required", "Erforderlich")
        case .optional: L10n.string("feature.permission.optional", "Optional")
        case .operationScoped: L10n.string("feature.permission.operation", "Erst bei Aktion")
        }
    }
}

struct DisplayPilotFeaturePermissionUse: Codable, Equatable, Hashable, Sendable {
    let kind: PermissionKind
    let scope: DisplayPilotFeaturePermissionScope
}
