import Foundation

@MainActor
extension InputSwitchStore {
    var isInputProfilesEnabled: Bool {
        isCoreFeatureEnabled(.inputProfiles)
    }

    var isDisplayPowerEnabled: Bool {
        isCoreFeatureEnabled(.displayPower)
    }

    var isDDCProbeEnabled: Bool {
        isCoreFeatureEnabled(.displayControl) && isInputProfilesEnabled
    }

    func requireInputProfilesEnabled() throws {
        try requireCoreFeatureEnabled(
            .inputProfiles,
            disabledError: .inputProfilesDisabled,
            accessError: .inputProfilesAccessRequired
        )
    }

    func requireDisplayPowerEnabled() throws {
        try requireCoreFeatureEnabled(
            .displayPower,
            disabledError: .displayPowerDisabled,
            accessError: .displayPowerAccessRequired
        )
    }

    func isCoreFeatureEnabled(_ id: DisplayPilotFeatureID) -> Bool {
        let isConfigured = DisplayPilotFeatureCatalog.isEnabled(
            id,
            settings: settingsStore.settings
        )
        return (isConfigured || WorkspaceFeatureRecoveryContext.permits(id))
            && coreFeatureAccessProvider(id)
    }

    private func requireCoreFeatureEnabled(
        _ id: DisplayPilotFeatureID,
        disabledError: InputSwitchError,
        accessError: InputSwitchError
    ) throws {
        guard DisplayPilotFeatureCatalog.isEnabled(id, settings: settingsStore.settings)
                || WorkspaceFeatureRecoveryContext.permits(id)
        else {
            throw disabledError
        }
        guard coreFeatureAccessProvider(id) else {
            throw accessError
        }
    }
}
