import Carbon.HIToolbox
import Foundation

extension HotKeyAction {
    static let quickActionShortcuts: [HotKeyAction] = [.switchAudioOutput, .toggleMicrophoneMute, .pastePlainText]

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
        case .switchAudioOutput:
            .defaultSwitchAudioOutput
        case .toggleMicrophoneMute:
            .defaultToggleMicrophoneMute
        case .pastePlainText:
            .defaultPastePlainText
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
        case .switchAudioOutput:
            "displayPilot.hotKey.switchAudioOutput"
        case .toggleMicrophoneMute:
            "displayPilot.hotKey.toggleMicrophoneMute"
        case .pastePlainText:
            "displayPilot.hotKey.pastePlainText"
        }
    }
}

extension AppHotKey {
    static let defaultSwitchAudioOutput = AppHotKey(
        keyCode: 31,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "O"
    )

    static let defaultToggleMicrophoneMute = AppHotKey(
        keyCode: 1,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "S"
    )

    static let defaultPastePlainText = AppHotKey(
        keyCode: 9,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "V"
    )

    /// No combination recorded. Never registered.
    static let unassigned = AppHotKey(keyCode: 0xFFFF, modifiers: 0, keyLabel: "–")

    var isUnassigned: Bool { keyCode == Self.unassigned.keyCode && modifiers == 0 }
}
