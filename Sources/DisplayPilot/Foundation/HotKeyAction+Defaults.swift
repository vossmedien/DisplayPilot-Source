import Foundation

extension HotKeyAction {
    var defaultShortcut: AppHotKey {
        switch self {
        case .displayToggle:
            .defaultDisplayToggle
        case .brightnessReset:
            .defaultBrightnessReset
        case .displayArrangement:
            .defaultDisplayArrangement
        case .snapHUD:
            .defaultSnapHUD
        case .presentationMode:
            .defaultPresentationMode
        case .commandPalette:
            .defaultCommandPalette
        case .quickPanel:
            .defaultQuickPanel
        }
    }

    var legacyDefaultsKey: String {
        switch self {
        case .displayToggle:
            "displayPilot.hotKey.displayToggle"
        case .brightnessReset:
            "displayPilot.hotKey.brightnessReset"
        case .displayArrangement:
            "displayPilot.hotKey.displayArrangement"
        case .snapHUD:
            "displayPilot.hotKey.snapHUD"
        case .presentationMode:
            "displayPilot.hotKey.presentationMode"
        case .commandPalette:
            "displayPilot.hotKey.commandPalette"
        case .quickPanel:
            "displayPilot.hotKey.quickPanel"
        }
    }
}
