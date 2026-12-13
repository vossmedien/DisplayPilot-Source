import Foundation

@MainActor
extension AppContainer {
    static func makeCommercialRuntime(
        settingsStore: DisplayPilotSettingsStore,
        distributionProfile: DistributionProfile
    ) -> (
        configuration: CommercialConfiguration,
        stateStore: CommercialStateStore,
        updateProvider: any UpdateProviding
    ) {
        let configuration = CommercialConfiguration.current(profile: distributionProfile)
        let stateStore = CommercialStateStore(configuration: configuration)
        settingsStore.setPersistentChangesAllowed(stateStore.allowsApplicationRuntime)
        stateStore.runtimeAuthorizationDidChange = { [weak settingsStore] isAllowed in
            settingsStore?.setPersistentChangesAllowed(isAllowed)
        }
        let updateProvider = UpdateProviderFactory.make(
            configuration: configuration,
            commercialStateStore: stateStore
        )
        return (configuration, stateStore, updateProvider)
    }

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
        settingsStore: DisplayPilotSettingsStore,
        commercialStateStore: CommercialStateStore
    ) -> (
        runtime: DisplayPilotFeatureRuntimeAccessProvider,
        recovery: DisplayPilotFeatureRuntimeAccessProvider,
        mutation: DisplayPilotFeatureRuntimeAccessProvider
    ) {
        let runtime: DisplayPilotFeatureRuntimeAccessProvider = { id in
            guard commercialStateStore.allowsApplicationRuntime,
                  commercialStateStore.allowsProductActions
            else { return false }
            return DisplayPilotFeatureCatalog.hasRuntimeAccess(
                id,
                settings: settingsStore.settings
            ) { descriptor in
                commercialStateStore.featureAccessState(for: descriptor).isAllowed
            }
        }
        let recovery: DisplayPilotFeatureRuntimeAccessProvider = { id in
            guard commercialStateStore.allowsApplicationRuntime,
                  commercialStateStore.allowsProductActions
            else { return false }
            return DisplayPilotFeatureCatalog.hasProductAccess(id) { descriptor in
                commercialStateStore.featureAccessState(for: descriptor).isAllowed
            }
        }
        let mutation: DisplayPilotFeatureRuntimeAccessProvider = { id in
            guard commercialStateStore.allowsApplicationRuntime,
                  commercialStateStore.allowsProductActions
            else { return false }
            return DisplayPilotFeatureCatalog.hasConfigurationMutationAccess(
                id,
                settings: settingsStore.settings
            ) { descriptor in
                commercialStateStore.featureAccessState(for: descriptor).isAllowed
            }
        }
        return (runtime, recovery, mutation)
    }

    static func makeClipboardFeatureRuntimeAccessProvider(
        settingsStore: DisplayPilotSettingsStore,
        commercialStateStore: CommercialStateStore
    ) -> ClipboardFeatureRuntimeAccessProvider {
        { [weak settingsStore, weak commercialStateStore] id in
            guard let settingsStore, let commercialStateStore,
                  commercialStateStore.allowsApplicationRuntime,
                  commercialStateStore.allowsProductActions
            else { return false }
            return DisplayPilotFeatureCatalog.hasRuntimeAccess(
                id,
                settings: settingsStore.settings
            ) { descriptor in
                commercialStateStore.featureAccessState(for: descriptor).isAllowed
            }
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
        distributionProfile: DistributionProfile,
        commercialConfiguration: CommercialConfiguration,
        commercialStateStore: CommercialStateStore
    ) -> DeviceSyncManager {
        let keyStore: any ClipboardKeyStoring = uiQAMode?.makeDeviceSyncKeyStore()
            ?? KeychainClipboardKeyStore()
        return DeviceSyncManager(
            baseURL: commercialConfiguration.deviceSyncRelayBaseURL,
            allowsLocalHTTP: distributionProfile.allowsRuntimeOverrides
                || commercialConfiguration.deviceSyncAllowsDevelopmentAccess,
            allowsDevelopmentAccess: commercialConfiguration.deviceSyncAllowsDevelopmentAccess,
            keyStore: keyStore,
            entitlementProvider: { [secureStore = commercialStateStore.secureStore] in
                (try? secureStore.string(for: .commercialProductReceiptV2))
                    ?? (try? secureStore.string(for: .commercialEntitlementToken))
            },
            commercialAccessRevocationHandler: { [weak commercialStateStore] in
                await commercialStateStore?.revalidateCommercialAccessAfterDeviceSyncRevocation()
            }
        )
    }
}
