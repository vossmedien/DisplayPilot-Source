import Foundation

enum DisplayPilotFeatureActivationTarget: Equatable, Sendable {
    case persistentOverride(defaultEnabled: Bool)
    case extendedResolutions
    case clipboard
    case clipboardShelf
    case clipboardOCR
    case clipboardTextExpansion
    case clipboardCategorization
    case clipboardMCP
    case clipboardSmartPaste
    case adaptiveDisplay
    case windowSnapHUD
    case windowDragSnap
    case windowTitleBarActions
    case windowShake
    case windowTabGroups
    case windowSwitcher
    case privacyGuard
    case builtInExtension(DisplayPilotExtensionID)
}

enum DisplayPilotFeatureOperationalRequirement: Equatable, Sendable {
    case none
    case clipboardSyncProvider
    case clipboardCustomScriptConsent
}

struct DisplayPilotFeatureDescriptor: Identifiable, Equatable, Sendable {
    let id: DisplayPilotFeatureID
    let titleKey: String
    let fallbackTitle: String
    let summaryKey: String
    let fallbackSummary: String
    let systemImage: String
    let category: DisplayPilotFeatureCategory
    let energyProfile: DisplayPilotFeatureEnergyProfile
    let resources: Set<DisplayPilotFeatureRuntimeResource>
    let permissions: Set<DisplayPilotFeaturePermissionUse>
    let activationTarget: DisplayPilotFeatureActivationTarget
    let operationalRequirement: DisplayPilotFeatureOperationalRequirement
    let settingsSection: SettingsSection
    let dependencies: Set<DisplayPilotFeatureID>
    let conflicts: Set<DisplayPilotFeatureID>
    let shortcutIDs: [String]
    let minimumTier: DisplayPilotProductTier
    let preservesDataWhenDisabled: Bool

    init(
        id: DisplayPilotFeatureID,
        titleKey: String,
        fallbackTitle: String,
        summaryKey: String,
        fallbackSummary: String,
        systemImage: String,
        category: DisplayPilotFeatureCategory,
        energyProfile: DisplayPilotFeatureEnergyProfile,
        resources: Set<DisplayPilotFeatureRuntimeResource>,
        permissions: Set<DisplayPilotFeaturePermissionUse>,
        activationTarget: DisplayPilotFeatureActivationTarget,
        operationalRequirement: DisplayPilotFeatureOperationalRequirement = .none,
        settingsSection: SettingsSection,
        dependencies: Set<DisplayPilotFeatureID> = [],
        conflicts: Set<DisplayPilotFeatureID> = [],
        shortcutIDs: [String] = [],
        minimumTier: DisplayPilotProductTier = .free,
        preservesDataWhenDisabled: Bool = true
    ) {
        self.id = id
        self.titleKey = titleKey
        self.fallbackTitle = fallbackTitle
        self.summaryKey = summaryKey
        self.fallbackSummary = fallbackSummary
        self.systemImage = systemImage
        self.category = category
        self.energyProfile = energyProfile
        self.resources = resources
        self.permissions = permissions
        self.activationTarget = activationTarget
        self.operationalRequirement = operationalRequirement
        self.settingsSection = settingsSection
        self.dependencies = dependencies
        self.conflicts = conflicts
        self.shortcutIDs = shortcutIDs
        self.minimumTier = minimumTier
        self.preservesDataWhenDisabled = preservesDataWhenDisabled
    }

    var title: String { L10n.string(titleKey, fallbackTitle) }
    var summary: String { L10n.string(summaryKey, fallbackSummary) }
}

enum DisplayPilotFeatureRuntimeDisplayState: Equatable, Sendable {
    case disabled
    case enabled
    case onDemand
    case starting
    case paused
    case background
    case active
    case blocked

    var title: String {
        switch self {
        case .disabled: L10n.string("feature.runtime.disabled", "Inaktiv")
        case .enabled: L10n.string("feature.runtime.enabled", "Eingeschaltet")
        case .onDemand: L10n.string("feature.runtime.onDemand", "Bereit bei Bedarf")
        case .starting: L10n.string("feature.runtime.starting", "Wird gestartet")
        case .paused: L10n.string("feature.runtime.paused", "Pausiert")
        case .background: L10n.string("feature.runtime.background", "Im Hintergrund aktiv")
        case .active: L10n.string("feature.runtime.active", "Gerade aktiv")
        case .blocked: L10n.string("feature.runtime.blocked", "Blockiert")
        }
    }
}

struct DisplayPilotFeaturePermissionUsage: Equatable, Identifiable, Sendable {
    let featureID: DisplayPilotFeatureID
    let featureTitle: String
    let scope: DisplayPilotFeaturePermissionScope

    var id: String { "\(featureID.rawValue):\(scope.rawValue)" }
}

struct DisplayPilotPermissionUsageContext: Equatable, Sendable {
    var launchAtLoginEnabled: Bool

    init(launchAtLoginEnabled: Bool = false) {
        self.launchAtLoginEnabled = launchAtLoginEnabled
    }
}
