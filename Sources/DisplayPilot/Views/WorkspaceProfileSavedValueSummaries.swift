import Foundation

extension WorkspaceProfileSettingsSection {
    func scalingSummary(for profile: WorkspaceProfile) -> WorkspaceBuilderSavedValueSummary {
        WorkspaceBuilderSavedValueSummary.scaling(
            profile.scalingOptionIDByDisplayID,
            displayTitle: displayTitle(forStoredDisplayID:),
            optionTitle: scaleOptionTitle(displayID:optionID:)
        )
    }

    func brightnessSummary(for profile: WorkspaceProfile) -> WorkspaceBuilderSavedValueSummary {
        WorkspaceBuilderSavedValueSummary.brightness(
            profile.brightnessByDisplayID,
            displayTitle: displayTitle(forStoredDisplayID:)
        )
    }

    func powerSummary(for profile: WorkspaceProfile) -> WorkspaceBuilderSavedValueSummary {
        WorkspaceBuilderSavedValueSummary.power(
            profile.powerStateByDisplayID,
            displayTitle: displayTitle(forStoredDisplayID:)
        )
    }

    func automationSummary(for profile: WorkspaceProfile) -> WorkspaceBuilderSavedValueSummary {
        WorkspaceBuilderSavedValueSummary.count(automationRuleCount(for: profile))
    }

    func windowSwitcherScopeTitle(for profile: WorkspaceProfile) -> String {
        profile.windowSwitcherScope?.screenScope.title ??
            L10n.string("workspace.builder.notChanged", "Wird nicht geändert")
    }

    func windowSwitcherScopeDetail(for profile: WorkspaceProfile) -> String? {
        guard let scope = profile.windowSwitcherScope else {
            return nil
        }

        return L10n.format(
            "workspace.builder.saved.switcherScope",
            "Space: %@ · Shortcut: %@",
            scope.spaceScope.title,
            scope.primaryShortcutScope.title
        )
    }

    private func scaleOptionTitle(displayID: String, optionID: String) -> String? {
        guard let display = display(forStoredDisplayID: displayID),
              let option = scalingStore.options(for: display).first(where: { $0.id == optionID })
        else {
            return nil
        }

        return "\(option.title) · \(option.detail)"
    }

    private func displayTitle(forStoredDisplayID displayID: String) -> String {
        if displayID == InputSwitchStore.lgPowerStateID {
            return L10n.string("workspace.builder.saved.lgWebOS", "LG webOS")
        }

        return display(forStoredDisplayID: displayID)?.name ?? displayID
    }

    private func display(forStoredDisplayID displayID: String) -> DimmableDisplay? {
        dimmingStore.displays.first { display in
            WorkspaceProfileStore.displayKey(for: display) == displayID ||
                display.persistentID == displayID ||
                "display-\(display.id)" == displayID ||
                String(display.id) == displayID
        }
    }
}
