import SwiftUI

extension WorkspaceProfileSettingsSection {
    func displayGroup(_ profile: WorkspaceProfile) -> some View {
        WorkspaceBuilderGroupCard(
            group: .displays,
            isEnabled: Binding(
                get: { profile.displayPresetID != nil },
                set: { enabled in
                    enabled
                        ? workspaceProfileStore.captureCurrentLayout(from: displayStore)
                        : workspaceProfileStore.updateSelectedProfile { $0.displayPresetID = nil }
                }
            ),
            savedValue: displayPresetTitle(for: profile),
            notice: groupNotice(.displays, profile: profile),
            captureAction: { workspaceProfileStore.captureCurrentLayout(from: displayStore) }
        ) {
            Picker(
                L10n.string("workspace.displayLayout", "Display-Layout"),
                selection: Binding<String?>(
                    get: { profile.displayPresetID },
                    set: { newValue in workspaceProfileStore.updateSelectedProfile { $0.displayPresetID = newValue } }
                )
            ) {
                ForEach(displayPresetOptions(for: profile)) { preset in
                    Text(preset.title).tag(Optional(preset.id))
                }
            }
            .labelsHidden()
        }
    }

    func inputGroup(_ profile: WorkspaceProfile) -> some View {
        WorkspaceBuilderGroupCard(
            group: .inputs,
            isEnabled: Binding(
                get: { profile.inputRouteProfileID != nil },
                set: { enabled in
                    workspaceProfileStore.updateSelectedProfile {
                        $0.inputRouteProfileID = enabled ? inputSwitchStore.routingProfiles.first?.id : nil
                    }
                }
            ),
            savedValue: inputRouteTitle(for: profile),
            notice: groupNotice(.inputs, profile: profile),
            captureAction: { rememberCurrentInputs() }
        ) {
            Picker(
                L10n.string("workspace.inputRoute", "Input-Route"),
                selection: Binding<String?>(
                    get: { profile.inputRouteProfileID },
                    set: { newValue in workspaceProfileStore.updateSelectedProfile { $0.inputRouteProfileID = newValue } }
                )
            ) {
                ForEach(inputSwitchStore.routingProfiles) { route in
                    Text(inputSwitchStore.profileTitle(for: route)).tag(Optional(route.id))
                }
            }
            .labelsHidden()
        }
    }

    func scalingGroup(_ profile: WorkspaceProfile) -> some View {
        let summary = scalingSummary(for: profile)

        return WorkspaceBuilderGroupCard(
            group: .scaling,
            isEnabled: dictionaryBinding(
                isEmpty: { profile.scalingOptionIDByDisplayID.isEmpty },
                capture: {
                    workspaceProfileStore.captureCurrentScaling(
                        from: scalingStore,
                        displays: dimmingStore.displays
                    )
                },
                clear: { $0.scalingOptionIDByDisplayID = [:] }
            ),
            savedValue: summary.title,
            savedDetail: summary.detail,
            notice: groupNotice(.scaling, profile: profile),
            captureAction: {
                workspaceProfileStore.captureCurrentScaling(
                    from: scalingStore,
                    displays: dimmingStore.displays
                )
            }
        )
    }

    func brightnessGroup(_ profile: WorkspaceProfile) -> some View {
        let summary = brightnessSummary(for: profile)

        return WorkspaceBuilderGroupCard(
            group: .brightness,
            isEnabled: dictionaryBinding(
                isEmpty: { profile.brightnessByDisplayID.isEmpty },
                capture: { workspaceProfileStore.captureCurrentBrightness(from: dimmingStore) },
                clear: { $0.brightnessByDisplayID = [:] }
            ),
            savedValue: summary.title,
            savedDetail: summary.detail,
            notice: groupNotice(.brightness, profile: profile),
            captureAction: { workspaceProfileStore.captureCurrentBrightness(from: dimmingStore) }
        )
    }

    func powerGroup(_ profile: WorkspaceProfile) -> some View {
        let summary = powerSummary(for: profile)

        return WorkspaceBuilderGroupCard(
            group: .power,
            isEnabled: dictionaryBinding(
                isEmpty: { profile.powerStateByDisplayID.isEmpty },
                capture: {
                    workspaceProfileStore.captureCurrentPower(
                        from: inputSwitchStore,
                        displays: dimmingStore.displays
                    )
                },
                clear: { $0.powerStateByDisplayID = [:] }
            ),
            savedValue: summary.title,
            savedDetail: summary.detail,
            notice: groupNotice(.power, profile: profile),
            captureAction: {
                workspaceProfileStore.captureCurrentPower(
                    from: inputSwitchStore,
                    displays: dimmingStore.displays
                )
            }
        )
    }
}
