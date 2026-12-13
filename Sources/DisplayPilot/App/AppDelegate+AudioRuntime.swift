import Foundation

extension AppDelegate {
    /// Wires the two audio features: playing together on several devices and
    /// the per-app mixer. Each is switched independently in the feature toolbox;
    /// switching one off stops everything it runs.
    func configureAudioRuntime() {
        // A TV's own volume (webOS) lets calibration raise it instead of dimming the rest.
        MultiOutputAudioStore.shared.externalOutputVolume = inputSwitchStore
        MultiOutputAudioStore.shared.refresh()
        container.settingsStore.$settings
            .map { $0.featureOverridesByID[DisplayPilotFeatureID.multiOutputAudio.rawValue] }
            .removeDuplicates()
            .sink { [weak self] _ in
                guard let self, !isCoreFeatureEnabled(.multiOutputAudio), MultiOutputAudioStore.shared.isActive else { return }
                MultiOutputAudioStore.shared.deactivate()
            }
            .store(in: &cancellables)

        let appVolumeStore = AppVolumeStore.shared ?? AppVolumeStore(
            settingsStore: container.settingsStore,
            featureAccess: { [weak self] in self?.isCoreFeatureEnabled(.appVolume) == true }
        )
        AppVolumeStore.shared = appVolumeStore
        appVolumeStore.start()
        AppVolumeStatusItemController.shared = AppVolumeStatusItemController.shared ?? AppVolumeStatusItemController(store: appVolumeStore)
        focusedMediaKeyService?.appVolumeKeyHandler = { command in
            guard let entry = appVolumeStore.adjustFrontmostApp(by: command.delta) else { return }
            AppVolumeHUDController.shared.show(entry, maximumLevel: appVolumeStore.settings.maximumLevel)
        }
        container.settingsStore.$settings
            .map { $0.featureOverridesByID[DisplayPilotFeatureID.appVolume.rawValue] }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in DispatchQueue.main.async { self?.configureFocusedMediaKeys() } }
            .store(in: &cancellables)
    }
}
