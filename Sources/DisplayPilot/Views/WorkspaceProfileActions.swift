import SwiftUI

extension WorkspaceProfileSettingsSection {
    @ViewBuilder
    var statusMessages: some View {
        if let message = workspaceProfileStore.lastMessage {
            StatusMessageView(message: message, style: .info)
        }

        if let error = workspaceProfileStore.lastError {
            StatusMessageView(message: error, style: .error)
        }

        if let message = workspaceAutopilotStore.lastMessage {
            StatusMessageView(message: message, style: .info)
        }

        if let error = workspaceAutopilotStore.lastError {
            StatusMessageView(message: error, style: .error)
        }
    }

    func dictionaryBinding(
        isEmpty: @escaping () -> Bool,
        capture: @escaping () -> Void,
        clear: @escaping (inout WorkspaceProfile) -> Void
    ) -> Binding<Bool> {
        Binding(
            get: { !isEmpty() },
            set: { enabled in
                if enabled {
                    capture()
                } else {
                    workspaceProfileStore.updateSelectedProfile(clear)
                }
            }
        )
    }

    func displayPresetOptions(for profile: WorkspaceProfile) -> [DisplayPreset] {
        var presets = visibleDisplayPresets
        guard let selectedPreset = DisplayPreset.preset(withID: profile.displayPresetID),
              !presets.contains(where: { $0.id == selectedPreset.id })
        else {
            return presets
        }

        presets.append(selectedPreset)
        return presets
    }

    func apply(_ profile: WorkspaceProfile) {
        workspaceAutopilotStore.prepare(profile)
    }

    func displayPresetTitle(for profile: WorkspaceProfile) -> String {
        visibleDisplayPresets.first { $0.id == profile.displayPresetID }?.title ??
            DisplayPreset.preset(withID: profile.displayPresetID)?.title ??
            L10n.string("workspace.builder.notChanged", "Wird nicht geändert")
    }

    func inputRouteTitle(for profile: WorkspaceProfile) -> String {
        guard let routeID = profile.inputRouteProfileID,
              let route = inputSwitchStore.routingProfile(withID: routeID)
        else {
            return L10n.string("workspace.builder.notChanged", "Wird nicht geändert")
        }

        return inputSwitchStore.profileTitle(for: route)
    }

    func windowLayoutTitle(for profile: WorkspaceProfile) -> String {
        guard let snapshotID = profile.windowLayoutSnapshotID,
              let snapshot = windowLayoutStore.snapshot(withID: snapshotID)
        else {
            return L10n.string("workspace.builder.notChanged", "Wird nicht geändert")
        }

        return snapshot.name
    }

    func alwaysAwakeTitle(for profile: WorkspaceProfile) -> String {
        switch profile.alwaysAwakeEnabled {
        case .none:
            L10n.string("workspace.builder.notChanged", "Wird nicht geändert")
        case .some(true):
            L10n.string("workspace.alwaysAwakeEnable", "Aktivieren")
        case .some(false):
            L10n.string("workspace.alwaysAwakeDisable", "Deaktivieren")
        }
    }

    func alwaysAwakeSelectionValue(for value: Bool?) -> Int {
        value == false ? 0 : 1
    }

    func alwaysAwakeValue(for selection: Int) -> Bool? {
        selection == 1
    }

    func countTitle(_ count: Int) -> String {
        count > 0
            ? L10n.plural(
                "workspace.summary.count",
                count: count,
                zero: "Nichts gespeichert",
                one: "Ein Wert gespeichert",
                other: "%d Werte gespeichert"
            )
            : L10n.string("workspace.builder.notChanged", "Wird nicht geändert")
    }

    func rememberCurrentInputs() {
        guard let profile = workspaceProfileStore.selectedProfile,
              let routeID = profile.inputRouteProfileID,
              let route = inputSwitchStore.routingProfile(withID: routeID)
        else {
            return
        }

        inputSwitchStore.rememberCurrentInputs(for: route, devices: inputSwitchStore.connectedDevices(for: dimmingStore.displays))
    }

    func captureWindowLayoutIntoProfile() {
        if let snapshot = windowLayoutStore.captureNewLayout() {
            workspaceProfileStore.updateSelectedProfile { $0.windowLayoutSnapshotID = snapshot.id }
        }
    }

    func captureWorkspaceBundle() {
        workspaceProfileStore.captureCurrentLayout(from: displayStore)
        workspaceProfileStore.captureCurrentBrightness(from: dimmingStore)
        workspaceProfileStore.captureCurrentScaling(from: scalingStore, displays: dimmingStore.displays)
        workspaceProfileStore.captureCurrentPower(from: inputSwitchStore, displays: dimmingStore.displays)
        workspaceProfileStore.captureCurrentAlwaysAwake(from: alwaysAwakeStore)
        workspaceProfileStore.captureCurrentWindowSwitcherScope(from: windowSwitcherStore)
        captureWindowLayoutIntoProfile()
        if let profile = workspaceProfileStore.selectedProfile {
            addAutomationTemplates(for: profile)
        }
    }

    func addAutomationTemplates(for profile: WorkspaceProfile) {
        automationStore.addWorkspaceAutomationTemplates(for: profile)
        workspaceProfileStore.updateSelectedProfile {
            $0.automationRuleIDs = automationStore.rules
                .filter { rule in
                    rule.actions.contains { action in
                        action == .applyWorkspaceProfile(profileID: profile.id)
                    }
                }
                .map(\.id)
        }
    }

    func automationRuleCount(for profile: WorkspaceProfile) -> Int {
        let linkedIDs = Set(profile.automationRuleIDs)
        return automationStore.rules.filter { rule in
            linkedIDs.contains(rule.id) ||
                rule.actions.contains { action in
                    action == .applyWorkspaceProfile(profileID: profile.id)
                }
        }.count
    }
}
