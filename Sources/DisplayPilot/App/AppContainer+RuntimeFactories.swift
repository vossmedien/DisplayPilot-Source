import Foundation

@MainActor
extension AppContainer {
    func makeWorkspaceAutopilotStore() -> WorkspaceAutopilotStore {
        WorkspaceAutopilotStore(
            workspaceProfileStore: workspaceProfileStore,
            displayStore: displayStore,
            inputSwitchStore: inputSwitchStore,
            dimmingStore: dimmingStore,
            scalingStore: scalingStore,
            windowLayoutStore: windowLayoutStore,
            windowRecoveryService: windowRecoveryService,
            alwaysAwakeStore: alwaysAwakeStore,
            windowSwitcherStore: windowSwitcherStore,
            menuBarControlStore: menuBarControlStore,
            settingsStore: settingsStore,
            privacyGuardStore: privacyGuardStore,
            automationClient: automationStore
        )
    }

    static func makeFeatureAccessProviders(
        settingsStore: DisplayPilotSettingsStore
    ) -> (
        runtime: DisplayPilotFeatureRuntimeAccessProvider,
        mutation: DisplayPilotFeatureRuntimeAccessProvider
    ) {
        let runtime: DisplayPilotFeatureRuntimeAccessProvider = { id in
            DisplayPilotFeatureCatalog.hasRuntimeAccess(id, settings: settingsStore.settings)
        }
        let mutation: DisplayPilotFeatureRuntimeAccessProvider = { id in
            DisplayPilotFeatureCatalog.hasConfigurationMutationAccess(id, settings: settingsStore.settings)
        }
        return (runtime, mutation)
    }

    static func makeClipboardFeatureRuntimeAccessProvider(
        settingsStore: DisplayPilotSettingsStore
    ) -> ClipboardFeatureRuntimeAccessProvider {
        { [weak settingsStore] id in
            guard let settingsStore else { return false }
            return DisplayPilotFeatureCatalog.hasRuntimeAccess(id, settings: settingsStore.settings)
        }
    }

    static func makeClipboardCaptureSessionFactory(
        isUIQA: Bool
    ) -> ClipboardCaptureStore.SessionFactory? {
        guard isUIQA else { return nil }
        return { @MainActor @Sendable _, _ in
            DisplayPilotUIQANoopClipboardCaptureSession()
        }
    }

    static func makeDeviceSyncManager(
        uiQAMode: DisplayPilotUIQAMode?,
        distributionProfile: DistributionProfile
    ) -> DeviceSyncManager {
        let configuration = DeviceSyncConfiguration.current(profile: distributionProfile)
        let keyStore: any ClipboardKeyStoring = uiQAMode?.makeDeviceSyncKeyStore()
            ?? KeychainClipboardKeyStore()
        return DeviceSyncManager(
            baseURL: configuration.relayBaseURL,
            allowsLocalHTTP: distributionProfile.allowsRuntimeOverrides,
            relayToken: configuration.relayToken,
            keyStore: keyStore
        )
    }
}
