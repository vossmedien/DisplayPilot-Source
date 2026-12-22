import Combine
import Foundation

@MainActor
final class HotKeyStore: ObservableObject {
    static let shared = HotKeyStore()

    @Published private(set) var displayToggleShortcut: AppHotKey
    @Published private(set) var brightnessResetShortcut: AppHotKey
    @Published private(set) var displayArrangementShortcut: AppHotKey
    @Published private(set) var snapHUDShortcut: AppHotKey
    @Published private(set) var presentationModeShortcut: AppHotKey
    @Published private(set) var commandPaletteShortcut: AppHotKey
    @Published private(set) var quickPanelShortcut: AppHotKey
    @Published private(set) var switchAudioOutputShortcut: AppHotKey
    @Published private(set) var toggleMicrophoneMuteShortcut: AppHotKey
    @Published private(set) var pastePlainTextShortcut: AppHotKey

    private let settingsStore: DisplayPilotSettingsStore

    init(settingsStore: DisplayPilotSettingsStore = .shared) {
        self.settingsStore = settingsStore
        self.displayToggleShortcut = settingsStore.hotKey(for: .displayToggle)
        self.brightnessResetShortcut = settingsStore.hotKey(for: .brightnessReset)
        self.displayArrangementShortcut = settingsStore.hotKey(for: .displayArrangement)
        self.snapHUDShortcut = settingsStore.hotKey(for: .snapHUD)
        self.presentationModeShortcut = settingsStore.hotKey(for: .presentationMode)
        self.commandPaletteShortcut = settingsStore.hotKey(for: .commandPalette)
        self.quickPanelShortcut = settingsStore.hotKey(for: .quickPanel)
        self.switchAudioOutputShortcut = settingsStore.hotKey(for: .switchAudioOutput)
        self.toggleMicrophoneMuteShortcut = settingsStore.hotKey(for: .toggleMicrophoneMute)
        self.pastePlainTextShortcut = settingsStore.hotKey(for: .pastePlainText)
    }

    func shortcut(for action: HotKeyAction) -> AppHotKey {
        switch action {
        case .displayToggle:
            displayToggleShortcut
        case .brightnessReset:
            brightnessResetShortcut
        case .displayArrangement:
            displayArrangementShortcut
        case .snapHUD:
            snapHUDShortcut
        case .presentationMode:
            presentationModeShortcut
        case .commandPalette:
            commandPaletteShortcut
        case .quickPanel:
            quickPanelShortcut
        case .switchAudioOutput:
            switchAudioOutputShortcut
        case .toggleMicrophoneMute:
            toggleMicrophoneMuteShortcut
        case .pastePlainText:
            pastePlainTextShortcut
        }
    }

    var shortcutsByAction: [(action: HotKeyAction, shortcut: AppHotKey)] {
        HotKeyAction.allCases.map { action in
            (action, shortcut(for: action))
        }
    }

    func setShortcut(_ shortcut: AppHotKey, for action: HotKeyAction) {
        switch action {
        case .displayToggle:
            displayToggleShortcut = shortcut
        case .brightnessReset:
            brightnessResetShortcut = shortcut
        case .displayArrangement:
            displayArrangementShortcut = shortcut
        case .snapHUD:
            snapHUDShortcut = shortcut
        case .presentationMode:
            presentationModeShortcut = shortcut
        case .commandPalette:
            commandPaletteShortcut = shortcut
        case .quickPanel:
            quickPanelShortcut = shortcut
        case .switchAudioOutput:
            switchAudioOutputShortcut = shortcut
        case .toggleMicrophoneMute:
            toggleMicrophoneMuteShortcut = shortcut
        case .pastePlainText:
            pastePlainTextShortcut = shortcut
        }

        settingsStore.setHotKey(shortcut, for: action)
    }

    func restoreDefaults() {
        settingsStore.restoreDefaultHotKeys()
        reloadFromSettings()
    }

    func reloadFromSettings() {
        displayToggleShortcut = settingsStore.hotKey(for: .displayToggle)
        brightnessResetShortcut = settingsStore.hotKey(for: .brightnessReset)
        displayArrangementShortcut = settingsStore.hotKey(for: .displayArrangement)
        snapHUDShortcut = settingsStore.hotKey(for: .snapHUD)
        presentationModeShortcut = settingsStore.hotKey(for: .presentationMode)
        commandPaletteShortcut = settingsStore.hotKey(for: .commandPalette)
        quickPanelShortcut = settingsStore.hotKey(for: .quickPanel)
        switchAudioOutputShortcut = settingsStore.hotKey(for: .switchAudioOutput)
        toggleMicrophoneMuteShortcut = settingsStore.hotKey(for: .toggleMicrophoneMute)
        pastePlainTextShortcut = settingsStore.hotKey(for: .pastePlainText)
    }
}
