import Foundation

@MainActor
extension InputSwitchStore {
    var isLocalNetworkControlConfiguredEnabled: Bool {
        DisplayPilotFeatureCatalog.isEnabled(
            .localNetworkControl,
            settings: settingsStore.settings
        )
    }

    var isLocalNetworkControlEnabled: Bool {
        (isLocalNetworkControlConfiguredEnabled
            || WorkspaceFeatureRecoveryContext.permits(.localNetworkControl))
            && localNetworkControlAccessProvider()
    }

    func requireLocalNetworkControlEnabled() throws {
        guard isLocalNetworkControlConfiguredEnabled
                || WorkspaceFeatureRecoveryContext.permits(.localNetworkControl)
        else {
            throw InputSwitchError.localNetworkControlDisabled
        }
        guard localNetworkControlAccessProvider() else {
            throw InputSwitchError.localNetworkControlAccessRequired
        }
    }

    @discardableResult
    func requireLocalNetworkControlForAction() -> Bool {
        do {
            try requireLocalNetworkControlEnabled()
            return true
        } catch {
            handleInputError(error)
            return false
        }
    }
}
