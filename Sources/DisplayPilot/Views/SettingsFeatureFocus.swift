import SwiftUI

private struct SettingsFeatureFocusKey: EnvironmentKey {
    static let defaultValue: DisplayPilotFeatureID? = nil
}

extension EnvironmentValues {
    var settingsFeatureFocus: DisplayPilotFeatureID? {
        get { self[SettingsFeatureFocusKey.self] }
        set { self[SettingsFeatureFocusKey.self] = newValue }
    }
}

enum SettingsFeatureFocus {
    static let sectionTop = "settings-section-top"
    static let windowBehaviorIDs: Set<DisplayPilotFeatureID> = [
        .windowSnapHUD, .windowDragSnap, .windowTitleBarActions, .windowShake
    ]

    static func anchor(for id: DisplayPilotFeatureID) -> String {
        switch id {
        case .alwaysAwake, .launchAtLogin, .adaptiveDisplay, .extendedResolutions,
             .displayPower, .systemHealth, .commandPalette, .quickPanel,
             .focusedBrightnessKeys, .inputProfiles, .localNetworkControl,
             .clipboardHistory, .clipboardHygiene, .clipboardShelf, .clipboardSync,
             .clipboardCustomScripts, .windowTabGroups, .windowLayouts,
             .clipboardOCR, .clipboardCategorization, .clipboardSmartPaste,
             .clipboardTextExpansion, .clipboardMCP, .clipboardCleanURL,
             .windowSnapHUD, .windowDragSnap, .windowTitleBarActions, .windowShake:
            id.rawValue
        case .clipboardSequentialPaste: DisplayPilotFeatureID.clipboardShelf.rawValue
        case .focusedVolumeKeys: DisplayPilotFeatureID.focusedBrightnessKeys.rawValue
        default: sectionTop
        }
    }
}
