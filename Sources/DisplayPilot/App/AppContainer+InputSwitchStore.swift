import Foundation

@MainActor
extension AppContainer {
    static func makeInputSwitchStore(
        settingsStore: DisplayPilotSettingsStore,
        webOSService: any WebOSInputSwitching,
        ddcService: any DDCControlling,
        rateLimiter: HardwareCommandRateLimiter,
        commercialStateStore: CommercialStateStore
    ) -> InputSwitchStore {
        InputSwitchStore(
            settingsStore: settingsStore,
            webOSService: webOSService,
            ddcService: ddcService,
            rateLimiter: rateLimiter,
            coreFeatureAccessProvider: { [weak commercialStateStore] id in
                guard let commercialStateStore,
                      commercialStateStore.allowsApplicationRuntime,
                      commercialStateStore.allowsProductActions
                else { return false }
                return DisplayPilotFeatureCatalog.hasProductAccess(id) { descriptor in
                    commercialStateStore.featureAccessState(for: descriptor).isAllowed
                }
            },
            localNetworkControlAccessProvider: { [weak commercialStateStore] in
                guard let commercialStateStore,
                      commercialStateStore.allowsApplicationRuntime,
                      commercialStateStore.allowsProductActions
                else { return false }
                return DisplayPilotFeatureCatalog.hasProductAccess(.localNetworkControl) { descriptor in
                    commercialStateStore.featureAccessState(for: descriptor).isAllowed
                }
            }
        )
    }
}
