import Foundation

struct DisplayPilotSettings: Codable, Equatable, Sendable {
    static let currentSchemaVersion = 48

    var schemaVersion: Int
    var localDeviceIdentifier: String
    var appearance: AppAppearance
    var featureCenterTextSize: FeatureCenterTextSize
    var displayNamesByPersistentID: [String: String]
    var displayLayoutsByTopology: [String: RememberedDisplayLayout]
    var visualBrightnessByDisplayID: [String: Double]
    var followsFocusedDisplayForBrightnessKeys: Bool
    var followsFocusedDisplayForVolumeKeys: Bool
    var showsExtendedResolutions: Bool
    var hotKeys: [String: AppHotKey]
    var input: InputControlSettings
    var power: PowerControlSettings
    var alwaysAwake: AlwaysAwakeSettings
    var workspaceProfiles: [WorkspaceProfile]
    var activeWorkspaceProfileID: String?
    var windowLayoutSnapshots: [WindowLayoutSnapshot]
    var selectedWindowLayoutSnapshotID: String?
    var windowLayoutSnapshotIDByDisplayTopology: [String: String]
    var automation: AutomationSettings
    var setupAssistant: SetupAssistantSettings
    var windowSwitcher: WindowSwitcherSettings
    var windowManagement: WindowManagementSettings
    var menuBarControl: MenuBarControlSettings
    var clipboard: ClipboardSettings
    var privacyGuard: PrivacyGuardSettings
    var commandPalette: CommandPaletteSettings
    var adaptiveDisplay: AdaptiveDisplaySettings
    var recorder: RecorderProductSettings
    var systemHealth: SystemHealthSettings
    var extensions: ExtensionPlatformSettings
    var appVolume: AppVolumeSettings
    /// User intent for modules that predate a dedicated settings switch.
    /// Existing feature-specific settings remain authoritative everywhere else.
    var featureOverridesByID: [String: Bool]
    var featureSetup: FeatureSetupProgress?

    init(
        schemaVersion: Int = currentSchemaVersion,
        localDeviceIdentifier: String,
        appearance: AppAppearance = .system,
        featureCenterTextSize: FeatureCenterTextSize = .standard,
        displayNamesByPersistentID: [String: String] = [:],
        displayLayoutsByTopology: [String: RememberedDisplayLayout] = [:],
        visualBrightnessByDisplayID: [String: Double] = [:],
        followsFocusedDisplayForBrightnessKeys: Bool = false,
        followsFocusedDisplayForVolumeKeys: Bool = false,
        showsExtendedResolutions: Bool = false,
        hotKeys: [String: AppHotKey],
        input: InputControlSettings = InputControlSettings(),
        power: PowerControlSettings = PowerControlSettings(),
        alwaysAwake: AlwaysAwakeSettings = AlwaysAwakeSettings(),
        workspaceProfiles: [WorkspaceProfile] = [],
        activeWorkspaceProfileID: String? = nil,
        windowLayoutSnapshots: [WindowLayoutSnapshot] = [],
        selectedWindowLayoutSnapshotID: String? = nil,
        windowLayoutSnapshotIDByDisplayTopology: [String: String] = [:],
        automation: AutomationSettings = AutomationSettings(),
        setupAssistant: SetupAssistantSettings = SetupAssistantSettings(),
        windowSwitcher: WindowSwitcherSettings = WindowSwitcherSettings(),
        windowManagement: WindowManagementSettings = WindowManagementSettings(),
        menuBarControl: MenuBarControlSettings = MenuBarControlSettings(),
        clipboard: ClipboardSettings = ClipboardSettings(),
        privacyGuard: PrivacyGuardSettings = PrivacyGuardSettings(),
        commandPalette: CommandPaletteSettings = CommandPaletteSettings(),
        adaptiveDisplay: AdaptiveDisplaySettings = AdaptiveDisplaySettings(),
        recorder: RecorderProductSettings = RecorderProductSettings(),
        systemHealth: SystemHealthSettings = SystemHealthSettings(),
        extensions: ExtensionPlatformSettings = .defaults(),
        appVolume: AppVolumeSettings = AppVolumeSettings(),
        featureOverridesByID: [String: Bool] = [:],
        featureSetup: FeatureSetupProgress? = nil
    ) {
        self.schemaVersion = schemaVersion
        self.localDeviceIdentifier = localDeviceIdentifier
        self.appearance = appearance
        self.featureCenterTextSize = featureCenterTextSize
        self.displayNamesByPersistentID = displayNamesByPersistentID
        self.displayLayoutsByTopology = displayLayoutsByTopology
        self.visualBrightnessByDisplayID = visualBrightnessByDisplayID
        self.followsFocusedDisplayForBrightnessKeys = followsFocusedDisplayForBrightnessKeys
        self.followsFocusedDisplayForVolumeKeys = followsFocusedDisplayForVolumeKeys
        self.showsExtendedResolutions = showsExtendedResolutions
        self.hotKeys = hotKeys
        self.input = input
        self.power = power
        self.alwaysAwake = alwaysAwake
        self.workspaceProfiles = workspaceProfiles
        self.activeWorkspaceProfileID = activeWorkspaceProfileID
        self.windowLayoutSnapshots = windowLayoutSnapshots
        self.selectedWindowLayoutSnapshotID = selectedWindowLayoutSnapshotID
        self.windowLayoutSnapshotIDByDisplayTopology = windowLayoutSnapshotIDByDisplayTopology
        self.automation = automation
        self.setupAssistant = setupAssistant
        self.windowSwitcher = windowSwitcher
        self.windowManagement = windowManagement
        self.menuBarControl = menuBarControl
        self.clipboard = clipboard
        self.privacyGuard = privacyGuard
        self.commandPalette = commandPalette
        self.adaptiveDisplay = adaptiveDisplay
        self.recorder = recorder
        self.systemHealth = systemHealth
        self.extensions = extensions
        self.appVolume = appVolume
        self.featureOverridesByID = featureOverridesByID
        self.featureSetup = featureSetup
    }

    enum CodingKeys: String, CodingKey {
        case schemaVersion
        case localDeviceIdentifier
        case appearance
        case featureCenterTextSize
        case displayNamesByPersistentID
        case displayLayoutsByTopology
        case visualBrightnessByDisplayID
        case followsFocusedDisplayForBrightnessKeys
        case followsFocusedDisplayForVolumeKeys
        case showsExtendedResolutions
        case hotKeys
        case input
        case power
        case alwaysAwake
        case workspaceProfiles
        case activeWorkspaceProfileID
        case windowLayoutSnapshots
        case selectedWindowLayoutSnapshotID
        case windowLayoutSnapshotIDByDisplayTopology
        case automation
        case setupAssistant
        case windowSwitcher
        case windowManagement
        case menuBarControl
        case clipboard
        case privacyGuard
        case commandPalette
        case adaptiveDisplay
        case recorder
        case systemHealth
        case extensions
        case appVolume
        case featureOverridesByID
        case featureSetup
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.schemaVersion = try container.decodeIfPresent(Int.self, forKey: .schemaVersion) ?? Self.currentSchemaVersion
        self.localDeviceIdentifier = try container.decodeIfPresent(String.self, forKey: .localDeviceIdentifier) ?? ""
        self.appearance = try container.decodeIfPresent(AppAppearance.self, forKey: .appearance) ?? .system
        self.featureCenterTextSize = try container.decodeIfPresent(
            FeatureCenterTextSize.self, forKey: .featureCenterTextSize
        ) ?? .standard
        self.displayNamesByPersistentID = try container.decodeIfPresent([String: String].self, forKey: .displayNamesByPersistentID) ?? [:]
        self.displayLayoutsByTopology = try container.decodeIfPresent(
            [String: RememberedDisplayLayout].self,
            forKey: .displayLayoutsByTopology
        ) ?? [:]
        self.visualBrightnessByDisplayID = try container.decodeIfPresent([String: Double].self, forKey: .visualBrightnessByDisplayID) ?? [:]
        self.followsFocusedDisplayForBrightnessKeys = try container.decodeIfPresent(Bool.self, forKey: .followsFocusedDisplayForBrightnessKeys) ?? false
        self.followsFocusedDisplayForVolumeKeys = try container.decodeIfPresent(Bool.self, forKey: .followsFocusedDisplayForVolumeKeys) ?? false
        self.showsExtendedResolutions = try container.decodeIfPresent(Bool.self, forKey: .showsExtendedResolutions) ?? false
        self.hotKeys = try container.decodeIfPresent([String: AppHotKey].self, forKey: .hotKeys) ?? [:]
        self.input = try container.decodeIfPresent(InputControlSettings.self, forKey: .input) ?? InputControlSettings()
        self.power = try container.decodeIfPresent(PowerControlSettings.self, forKey: .power) ?? PowerControlSettings()
        self.alwaysAwake = try container.decodeIfPresent(AlwaysAwakeSettings.self, forKey: .alwaysAwake) ?? AlwaysAwakeSettings()
        self.workspaceProfiles = try container.decodeIfPresent([WorkspaceProfile].self, forKey: .workspaceProfiles) ?? []
        self.activeWorkspaceProfileID = try container.decodeIfPresent(String.self, forKey: .activeWorkspaceProfileID)
        self.windowLayoutSnapshots = try container.decodeIfPresent([WindowLayoutSnapshot].self, forKey: .windowLayoutSnapshots) ?? []
        self.selectedWindowLayoutSnapshotID = try container.decodeIfPresent(String.self, forKey: .selectedWindowLayoutSnapshotID)
        self.windowLayoutSnapshotIDByDisplayTopology = try container.decodeIfPresent(
            [String: String].self,
            forKey: .windowLayoutSnapshotIDByDisplayTopology
        ) ?? [:]
        self.automation = try container.decodeIfPresent(AutomationSettings.self, forKey: .automation) ?? AutomationSettings()
        self.setupAssistant = try container.decodeIfPresent(SetupAssistantSettings.self, forKey: .setupAssistant) ?? SetupAssistantSettings()
        self.windowSwitcher = try container.decodeIfPresent(WindowSwitcherSettings.self, forKey: .windowSwitcher) ?? WindowSwitcherSettings()
        self.windowManagement = try container.decodeIfPresent(WindowManagementSettings.self, forKey: .windowManagement) ?? WindowManagementSettings()
        self.menuBarControl = try container.decodeIfPresent(MenuBarControlSettings.self, forKey: .menuBarControl) ?? MenuBarControlSettings()
        self.clipboard = try container.decodeIfPresent(ClipboardSettings.self, forKey: .clipboard) ?? ClipboardSettings()
        self.privacyGuard = try container.decodeIfPresent(PrivacyGuardSettings.self, forKey: .privacyGuard) ?? PrivacyGuardSettings()
        self.commandPalette = try container.decodeIfPresent(CommandPaletteSettings.self, forKey: .commandPalette) ?? CommandPaletteSettings()
        self.adaptiveDisplay = try container.decodeIfPresent(AdaptiveDisplaySettings.self, forKey: .adaptiveDisplay) ?? AdaptiveDisplaySettings()
        self.recorder = try container.decodeIfPresent(RecorderProductSettings.self, forKey: .recorder) ?? RecorderProductSettings()
        self.systemHealth = try container.decodeIfPresent(SystemHealthSettings.self, forKey: .systemHealth) ?? SystemHealthSettings()
        self.extensions = try container.decodeIfPresent(ExtensionPlatformSettings.self, forKey: .extensions) ?? .defaults()
        self.appVolume = try container.decodeIfPresent(AppVolumeSettings.self, forKey: .appVolume) ?? AppVolumeSettings()
        self.featureOverridesByID = try container.decodeIfPresent(
            [String: Bool].self,
            forKey: .featureOverridesByID
        ) ?? [:]
        self.featureSetup = try container.decodeIfPresent(FeatureSetupProgress.self, forKey: .featureSetup)
    }
}
