import Foundation

@MainActor
extension AppContainer {
    static func makeInputSwitchStore(
        settingsStore: DisplayPilotSettingsStore,
        webOSService: any WebOSInputSwitching,
        ddcService: any DDCControlling,
        rateLimiter: HardwareCommandRateLimiter
    ) -> InputSwitchStore {
        InputSwitchStore(
            settingsStore: settingsStore,
            webOSService: webOSService,
            ddcService: ddcService,
            rateLimiter: rateLimiter
        )
    }
}
