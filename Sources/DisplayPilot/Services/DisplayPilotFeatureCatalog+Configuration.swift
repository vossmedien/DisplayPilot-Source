import Foundation

extension DisplayPilotFeatureCatalog {
    /// The same configuration mapping serves individual toggles and atomic setup.
    /// This changes user intent only; service reconciliation owns actual runtime.
    @discardableResult
    static func setConfiguredEnabled(
        _ enabled: Bool,
        descriptor: DisplayPilotFeatureDescriptor,
        settings: inout DisplayPilotSettings,
        configuresBehavior: Bool = false
    ) -> Bool {
        switch descriptor.activationTarget {
        case .persistentOverride:
            settings.featureOverridesByID[descriptor.id.rawValue] = enabled
            if configuresBehavior {
                switch descriptor.id {
                case .focusedBrightnessKeys: settings.followsFocusedDisplayForBrightnessKeys = enabled
                case .focusedVolumeKeys: settings.followsFocusedDisplayForVolumeKeys = enabled
                case .quickPanel: settings.commandPalette.isQuickPanelEnabled = enabled
                case .menuBarControl: settings.menuBarControl.isEnabled = enabled
                default: break
                }
            }
        case .extendedResolutions: settings.showsExtendedResolutions = enabled
        case .clipboard:
            guard !enabled || settings.clipboard.hasAcceptedPrivacyDisclosure else { return false }
            settings.clipboard.isEnabled = enabled
        case .clipboardShelf: settings.clipboard.isShelfEnabled = enabled
        case .clipboardOCR: settings.clipboard.isOCREnabled = enabled
        case .clipboardTextExpansion: settings.clipboard.isTextExpansionEnabled = enabled
        case .clipboardCategorization: settings.clipboard.isOnDeviceCategorizationEnabled = enabled
        case .clipboardMCP: settings.clipboard.isMCPEnabled = enabled
        case .clipboardSmartPaste: settings.clipboard.smartPaste.isEnabled = enabled
        case .adaptiveDisplay: settings.adaptiveDisplay.isEnabled = enabled
        case .windowSnapHUD: settings.windowManagement.isSnapHUDEnabled = enabled
        case .windowDragSnap: settings.windowManagement.isDragToEdgeSnapEnabled = enabled
        case .windowTitleBarActions: settings.windowManagement.isWindowActionClickEnabled = enabled
        case .windowShake: settings.windowManagement.isWindowShakeEnabled = enabled
        case .windowTabGroups: settings.windowManagement.isWindowTabGroupsEnabled = enabled
        case .windowSwitcher: settings.windowSwitcher.isEnabled = enabled
        case .privacyGuard: settings.privacyGuard.isEnabled = enabled
        case .builtInExtension(let id):
            var state = settings.extensions.state(for: id)
            state.isEnabled = enabled
            settings.extensions.statesByExtensionID[id.rawValue] = state
        }
        return true
    }
}
