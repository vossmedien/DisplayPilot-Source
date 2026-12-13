import AppKit
import Foundation
import UniformTypeIdentifiers

struct DisplayPilotBackupDocument: Codable, Equatable, Sendable {
    static let currentVersion = 11

    var version: Int
    var exportedAt: Date
    var settings: DisplayPilotBackupSettings

    init(
        version: Int = currentVersion,
        exportedAt: Date = Date(),
        settings: DisplayPilotBackupSettings
    ) {
        self.version = version
        self.exportedAt = exportedAt
        self.settings = settings
    }
}

struct DisplayPilotBackupSettings: Codable, Equatable, Sendable {
    var displayNamesByPersistentID: [String: String]
    var visualBrightnessByDisplayID: [String: Double]
    var followsFocusedDisplayForBrightnessKeys: Bool
    var followsFocusedDisplayForVolumeKeys: Bool
    var showsExtendedResolutions: Bool
    var hotKeys: [String: AppHotKey]
    var inputRoutingProfiles: [InputRoutingProfile]
    var power: DisplayPilotBackupPowerSettings
    var alwaysAwake: AlwaysAwakeSettings
    var workspaceProfiles: [WorkspaceProfile]
    var activeWorkspaceProfileID: String?
    var windowLayoutSnapshots: [WindowLayoutSnapshot]
    var selectedWindowLayoutSnapshotID: String?
    var windowLayoutSnapshotIDByDisplayTopology: [String: String]?
    var automation: AutomationSettings
    var setupAssistant: SetupAssistantSettings
    var windowSwitcher: WindowSwitcherSettings
    var windowManagement: WindowManagementSettings?
    var menuBarControl: MenuBarControlSettings?
    var clipboard: ClipboardSettings?
    var privacyGuard: PrivacyGuardSettings?
    var commandPalette: CommandPaletteSettings?
    var adaptiveDisplay: AdaptiveDisplaySettings?
    var recorder: RecorderProductSettings?
    var systemHealth: SystemHealthSettings?
    var extensions: ExtensionPlatformSettings?
    var featureOverridesByID: [String: Bool]?

    init(
        displayNamesByPersistentID: [String: String] = [:],
        visualBrightnessByDisplayID: [String: Double] = [:],
        followsFocusedDisplayForBrightnessKeys: Bool = false,
        followsFocusedDisplayForVolumeKeys: Bool = false,
        showsExtendedResolutions: Bool = false,
        hotKeys: [String: AppHotKey] = [:],
        inputRoutingProfiles: [InputRoutingProfile] = [],
        power: DisplayPilotBackupPowerSettings = DisplayPilotBackupPowerSettings(),
        alwaysAwake: AlwaysAwakeSettings = AlwaysAwakeSettings(),
        workspaceProfiles: [WorkspaceProfile] = [],
        activeWorkspaceProfileID: String? = nil,
        windowLayoutSnapshots: [WindowLayoutSnapshot] = [],
        selectedWindowLayoutSnapshotID: String? = nil,
        windowLayoutSnapshotIDByDisplayTopology: [String: String]? = [:],
        automation: AutomationSettings = AutomationSettings(),
        setupAssistant: SetupAssistantSettings = SetupAssistantSettings(),
        windowSwitcher: WindowSwitcherSettings = WindowSwitcherSettings(),
        windowManagement: WindowManagementSettings? = WindowManagementSettings(),
        menuBarControl: MenuBarControlSettings? = MenuBarControlSettings(),
        clipboard: ClipboardSettings? = ClipboardSettings(),
        privacyGuard: PrivacyGuardSettings? = PrivacyGuardSettings(),
        commandPalette: CommandPaletteSettings? = CommandPaletteSettings(),
        adaptiveDisplay: AdaptiveDisplaySettings? = AdaptiveDisplaySettings(),
        recorder: RecorderProductSettings? = RecorderProductSettings(),
        systemHealth: SystemHealthSettings? = SystemHealthSettings(),
        extensions: ExtensionPlatformSettings? = .defaults(),
        featureOverridesByID: [String: Bool]? = [:]
    ) {
        self.displayNamesByPersistentID = displayNamesByPersistentID
        self.visualBrightnessByDisplayID = visualBrightnessByDisplayID
        self.followsFocusedDisplayForBrightnessKeys = followsFocusedDisplayForBrightnessKeys
        self.followsFocusedDisplayForVolumeKeys = followsFocusedDisplayForVolumeKeys
        self.showsExtendedResolutions = showsExtendedResolutions
        self.hotKeys = hotKeys
        self.inputRoutingProfiles = inputRoutingProfiles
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
        self.featureOverridesByID = featureOverridesByID
    }
}

struct DisplayPilotBackupPowerSettings: Codable, Equatable, Sendable {
    var ultrawideUsesPhysicalPower: Bool
    var ultrawidePhysicalPowerStrategy: DDCPhysicalPowerStrategy
    var physicalPowerByDisplayID: [String: DisplayPhysicalPowerSettings]

    init(
        ultrawideUsesPhysicalPower: Bool = false,
        ultrawidePhysicalPowerStrategy: DDCPhysicalPowerStrategy = .standby,
        physicalPowerByDisplayID: [String: DisplayPhysicalPowerSettings] = [:]
    ) {
        self.ultrawideUsesPhysicalPower = ultrawideUsesPhysicalPower
        self.ultrawidePhysicalPowerStrategy = ultrawidePhysicalPowerStrategy
        self.physicalPowerByDisplayID = physicalPowerByDisplayID
    }
}

enum DisplayPilotBackupFileError: LocalizedError, Equatable {
    case invalidDocument
    case unsupportedVersion(Int)

    var errorDescription: String? {
        switch self {
        case .invalidDocument:
            L10n.string(
                "backup.import.invalidFile",
                "Die Datei ist kein gültiges DisplayPilot-Backup."
            )
        case .unsupportedVersion(let version):
            L10n.format(
                "backup.import.unsupportedVersion",
                "Dieses Backup verwendet Version %d. Diese DisplayPilot-Version unterstützt nur Version %d.",
                version,
                DisplayPilotBackupDocument.currentVersion
            )
        }
    }
}

struct DisplayPilotBackupFileService: Sendable {
    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    init() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        self.encoder = encoder
        self.decoder = decoder
    }

    func export(settings: DisplayPilotSettings, to url: URL) throws {
        let document = DisplayPilotBackupDocument(settings: settings.backupSettings())
        let data = try encoder.encode(document)
        try data.write(to: url, options: [.atomic])
    }

    func importSettings(from url: URL) throws -> DisplayPilotBackupSettings {
        let data = try Data(contentsOf: url)
        guard let document = try? decoder.decode(DisplayPilotBackupDocument.self, from: data) else {
            throw DisplayPilotBackupFileError.invalidDocument
        }

        guard document.version <= DisplayPilotBackupDocument.currentVersion else {
            throw DisplayPilotBackupFileError.unsupportedVersion(document.version)
        }

        return document.settings
    }

    func encodedDocument(for settings: DisplayPilotSettings) throws -> Data {
        let document = DisplayPilotBackupDocument(settings: settings.backupSettings())
        return try encoder.encode(document)
    }
}

@MainActor
struct DisplayPilotBackupPanelService {
    func exportURL() -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "DisplayPilot-Backup.json"
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }

    func importURL() -> URL? {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        guard panel.runModal() == .OK else {
            return nil
        }

        return panel.url
    }
}
