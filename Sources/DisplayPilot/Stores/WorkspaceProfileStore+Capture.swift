import Foundation

extension WorkspaceProfileStore {
    func captureCurrentLayout(from displayStore: DisplayStore) {
        if !displayStore.snapshot.displays.isEmpty {
            updateSelectedProfile {
                $0.displayPresetID = DisplayPreset.displaySetID(
                    activeDisplayKeys: displayStore.snapshot.activeExternalDisplayKeys
                )
            }
            return
        }

        guard let presetID = DisplayPreset.all.first(where: { preset in
            guard case .workspace(let scope) = preset.kind else {
                return false
            }

            return scope == displayStore.snapshot.state.workspaceScope
        })?.id else {
            return
        }

        updateSelectedProfile { $0.displayPresetID = presetID }
    }

    func captureCurrentBrightness(from dimmingStore: DimmingStore) {
        var brightnessByDisplayID: [String: Double] = [:]
        for display in dimmingStore.displays {
            brightnessByDisplayID[Self.displayKey(for: display)] = dimmingStore.brightness(for: display.id)
        }

        updateSelectedProfile { $0.brightnessByDisplayID = brightnessByDisplayID }
    }

    func captureCurrentScaling(from scalingStore: DisplayScalingStore, displays: [DimmableDisplay]) {
        var scaleByDisplayID: [String: String] = [:]
        for display in displays {
            guard let option = scalingStore.currentOption(for: display) else {
                continue
            }

            scaleByDisplayID[Self.displayKey(for: display)] = option.id
        }

        updateSelectedProfile { $0.scalingOptionIDByDisplayID = scaleByDisplayID }
    }

    func captureCurrentPower(from inputSwitchStore: InputSwitchStore, displays: [DimmableDisplay]) {
        updateSelectedProfile {
            $0.powerStateByDisplayID = inputSwitchStore.capturedPowerStates(for: displays)
        }
    }

    func captureCurrentAlwaysAwake(from alwaysAwakeStore: AlwaysAwakeStore) {
        updateSelectedProfile { $0.alwaysAwakeEnabled = alwaysAwakeStore.isEnabled }
    }

    func captureCurrentWindowSwitcherScope(from windowSwitcherStore: WindowSwitcherStore) {
        updateSelectedProfile {
            $0.windowSwitcherScope = WorkspaceWindowSwitcherScope(settings: windowSwitcherStore.settings)
        }
    }
}
