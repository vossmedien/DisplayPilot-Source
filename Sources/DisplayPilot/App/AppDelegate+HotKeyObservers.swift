import Combine
import Foundation

private struct QuickPanelRuntimeConfiguration: Equatable {
    let isAvailable: Bool
    let isEnabled: Bool

    var allowsPresentation: Bool { isAvailable && isEnabled }
}

extension AppDelegate {
    func observeHotKeyChanges() {
        observeHotKey(hotKeyStore.$displayToggleShortcut)
        observeHotKey(hotKeyStore.$brightnessResetShortcut)
        observeHotKey(hotKeyStore.$displayArrangementShortcut)
        observeHotKey(hotKeyStore.$snapHUDShortcut)
        observeHotKey(hotKeyStore.$presentationModeShortcut)
        observeHotKey(hotKeyStore.$commandPaletteShortcut)
        observeHotKey(hotKeyStore.$quickPanelShortcut)
        observeHotKey(hotKeyStore.$switchAudioOutputShortcut)
        observeHotKey(hotKeyStore.$toggleMicrophoneMuteShortcut)
        observeHotKey(hotKeyStore.$pastePlainTextShortcut)
        container.settingsStore.$settings
            .map { settings in
                [DisplayPilotFeatureID.appVolume, .clipboardHistory].map {
                    DisplayPilotFeatureCatalog.hasRuntimeAccess($0, settings: settings)
                }
            }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureHotKeys()
                }
            }
            .store(in: &cancellables)
        container.settingsStore.$settings
            .map { settings in
                QuickPanelRuntimeConfiguration(
                    isAvailable: settings.featureOverridesByID[
                        DisplayPilotFeatureID.quickPanel.rawValue
                    ] ?? true,
                    isEnabled: settings.commandPalette.isQuickPanelEnabled
                )
            }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] configuration in
                DispatchQueue.main.async { [weak self] in
                    self?.configureHotKeys()
                    if !configuration.allowsPresentation {
                        self?.quickPanelController?.hide()
                    }
                }
            }
            .store(in: &cancellables)
        container.settingsStore.$settings
            .map(\.privacyGuard.isEnabled)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureHotKeys()
                }
            }
            .store(in: &cancellables)
        container.settingsStore.$settings
            .map { settings in
                let screenshot = settings.extensions.state(for: .screenshotClipper)
                return [
                    screenshot.isEnabled,
                    ScreenshotClipperConfiguration(
                        configuration: screenshot.configuration
                    ).replacesSystemScreenshotShortcuts,
                    settings.extensions.state(for: .screenRecorder).isEnabled
                ]
            }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureHotKeys()
                }
            }
            .store(in: &cancellables)
    }

    private func observeHotKey(_ publisher: Published<AppHotKey>.Publisher) {
        publisher
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureHotKeys()
                }
            }
            .store(in: &cancellables)
    }
}
