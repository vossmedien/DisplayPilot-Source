import Combine
import Dispatch

private struct FocusedMediaKeyRuntimeConfiguration: Equatable {
    let followsFocusedDisplayForBrightnessKeys: Bool
    let followsFocusedDisplayForVolumeKeys: Bool
    let brightnessFeatureIsAvailable: Bool
    let volumeFeatureIsAvailable: Bool
}

extension AppDelegate {
    func observeFocusedMediaKeyChanges() {
        guard let dimmingStore else {
            return
        }

        dimmingStore.$followsFocusedDisplayForBrightnessKeys
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureFocusedMediaKeys()
                }
            }
            .store(in: &cancellables)

        inputSwitchStore.$followsFocusedDisplayForVolumeKeys
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureFocusedMediaKeys()
                }
            }
            .store(in: &cancellables)

        container.settingsStore.$settings
            .map {
                FocusedMediaKeyRuntimeConfiguration(
                    followsFocusedDisplayForBrightnessKeys: $0.followsFocusedDisplayForBrightnessKeys,
                    followsFocusedDisplayForVolumeKeys: $0.followsFocusedDisplayForVolumeKeys,
                    brightnessFeatureIsAvailable: $0.featureOverridesByID[
                        DisplayPilotFeatureID.focusedBrightnessKeys.rawValue
                    ] ?? true,
                    volumeFeatureIsAvailable: $0.featureOverridesByID[
                        DisplayPilotFeatureID.focusedVolumeKeys.rawValue
                    ] ?? true
                )
            }
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] configuration in
                DispatchQueue.main.async { [weak self] in
                    guard let self, let dimmingStore = self.dimmingStore else { return }
                    let followsBrightness = configuration.followsFocusedDisplayForBrightnessKeys
                    let followsVolume = configuration.followsFocusedDisplayForVolumeKeys
                    if dimmingStore.followsFocusedDisplayForBrightnessKeys != followsBrightness {
                        dimmingStore.followsFocusedDisplayForBrightnessKeys = followsBrightness
                    }
                    if self.inputSwitchStore.followsFocusedDisplayForVolumeKeys != followsVolume {
                        self.inputSwitchStore.followsFocusedDisplayForVolumeKeys = followsVolume
                    }
                    self.configureFocusedMediaKeys()
                }
            }
            .store(in: &cancellables)

        container.settingsStore.$settings
            .map(\.adaptiveDisplay)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                DispatchQueue.main.async { [weak self] in
                    self?.configureFocusedMediaKeys()
                }
            }
            .store(in: &cancellables)
    }
}
