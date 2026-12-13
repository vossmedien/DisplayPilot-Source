import Foundation

extension WorkspaceAutopilotStore {
    func captureUndoSnapshot() -> WorkspaceAutopilotUndoSnapshot {
        var brightness: [String: Double] = [:]
        var scaling: [String: String] = [:]
        for display in dimmingStore.displays {
            let key = WorkspaceProfileStore.displayKey(for: display)
            brightness[key] = dimmingStore.brightness(for: display.id)
            scaling[key] = scalingStore.currentOption(for: display)?.id
        }
        let layout: WindowLayoutSnapshot?
        if windowRecoveryService.hasAccessibilityPermission(prompt: false) {
            layout = try? windowRecoveryService.captureLayout(named: "DisplayPilot Undo")
        } else {
            layout = nil
        }
        return WorkspaceAutopilotUndoSnapshot(
            activeProfileID: workspaceProfileStore.activeProfileID,
            displayPresetID: currentDisplayPresetID(),
            inputRouteProfileID: inputSwitchStore.activeRoutingProfileID,
            inputSourceIDByDeviceID: inputSwitchStore.currentSourceIDByDeviceID,
            scalingOptionIDByDisplayID: scaling.compactMapValues { $0 },
            brightnessByDisplayID: brightness,
            powerStateByDisplayID: inputSwitchStore.capturedPowerStates(for: dimmingStore.displays),
            alwaysAwakeEnabled: alwaysAwakeStore.isEnabled,
            windowLayout: layout,
            windowSwitcherScope: WorkspaceWindowSwitcherScope(settings: windowSwitcherStore.settings),
            menuBarConfiguration: menuBarControlStore.configuration,
            clipboardAppRules: settingsStore.settings.clipboard.appRules,
            presentation: privacyGuardStore.settings.presentation,
            runningBundleIdentifiers: applicationService.runningBundleIdentifiers(),
            hiddenBundleIdentifiers: applicationService.hiddenBundleIdentifiers(),
            automationRuleEnabledByID: automationClient.enabledStateByRuleID,
            appVolume: AppVolumeStore.shared?.settings
        )
    }

    private func currentDisplayPresetID() -> String? {
        if !displayStore.snapshot.displays.isEmpty {
            return DisplayPreset.displaySetID(activeDisplayKeys: displayStore.snapshot.activeExternalDisplayKeys)
        }
        return DisplayPreset.all.first { preset in
            guard case .workspace(let scope) = preset.kind else { return false }
            return scope == displayStore.snapshot.state.workspaceScope
        }?.id
    }
}
