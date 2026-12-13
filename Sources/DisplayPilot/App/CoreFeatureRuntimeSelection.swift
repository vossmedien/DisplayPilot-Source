import Foundation

struct CoreFeatureRuntimeSelection: Equatable {
    let displayControl: Bool
    let windowManagement: Bool
    let automation: Bool
    let systemHealth: Bool
    let commandPalette: Bool
    let quickPanel: Bool
    let workspaceAutopilot: Bool
    let windowSwitcher: Bool
    let menuBar: Bool
    let clipboard: Bool
    let clipboardShelf: Bool
    let clipboardSequentialPaste: Bool
    let clipboardSync: Bool
    let clipboardTextExpansion: Bool
    let clipboardSmartPaste: Bool
    let clipboardHygiene: Bool
    let clipboardCleanURL: Bool
    let adaptiveDisplay: Bool
    let alwaysAwake: Bool
    let workspaceDependencyConfiguration: [String: Bool]

    init(settings: DisplayPilotSettings) {
        func override(_ id: DisplayPilotFeatureID, default defaultEnabled: Bool = true) -> Bool {
            settings.featureOverridesByID[id.rawValue] ?? defaultEnabled
        }
        displayControl = override(.displayControl)
        windowManagement = override(.windowManagement)
        automation = override(.automation)
        systemHealth = override(.systemHealth, default: false)
        commandPalette = override(.commandPalette)
        quickPanel = override(.quickPanel) && settings.commandPalette.isQuickPanelEnabled
        workspaceAutopilot = override(.workspaceAutopilot) && override(.workspaces)
        windowSwitcher = settings.windowSwitcher.isEnabled
        menuBar = override(.menuBarControl) && settings.menuBarControl.isEnabled
        clipboard = settings.clipboard.canAccessHistory
        clipboardShelf = clipboard && settings.clipboard.isShelfEnabled
        clipboardSequentialPaste = clipboard && override(.clipboardSequentialPaste)
        clipboardSync = clipboard
            && override(.clipboardSync)
            && settings.clipboard.syncProvider.isEnabled
        clipboardTextExpansion = clipboard && settings.clipboard.isTextExpansionEnabled
        clipboardSmartPaste = clipboard && settings.clipboard.smartPaste.isEnabled
        clipboardHygiene = clipboard && override(.clipboardHygiene) && settings.clipboard.hygiene.isActive
        clipboardCleanURL = clipboard && override(.clipboardCleanURL)
        adaptiveDisplay = displayControl && settings.adaptiveDisplay.isEnabled
        alwaysAwake = override(.alwaysAwake)
        let workspaceDependencyIDs: [DisplayPilotFeatureID] = [
            .displayControl, .extendedResolutions, .inputProfiles, .displayPower,
            .localNetworkControl,
            .workspaces, .workspaceAutopilot, .windowManagement, .windowLayouts,
            .windowTabGroups,
            .windowSwitcher, .menuBarControl, .clipboardHistory, .privacyGuard,
            .alwaysAwake, .automation
        ]
        workspaceDependencyConfiguration = Dictionary(uniqueKeysWithValues:
            workspaceDependencyIDs.compactMap { id in
                guard let descriptor = DisplayPilotFeatureCatalog.coreDescriptor(id: id) else {
                    return nil
                }
                return (
                    id.rawValue,
                    DisplayPilotFeatureCatalog.isConfiguredEnabled(
                        descriptor,
                        settings: settings
                    )
                )
            }
        )
    }
}
