import Foundation

extension AppContainer {
    static func makeWindowTabGroupStore(
        _ settingsStore: DisplayPilotSettingsStore,
        _ recoveryService: WindowRecoveryService,
        _ permissionChecker: any PermissionChecking,
        featureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider,
        recoveryAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider
    ) -> WindowTabGroupStore {
        WindowTabGroupStore(
            settingsStore: settingsStore,
            windowService: NativeWindowTabGroupWindowService(
                recoveryService: recoveryService,
                permissionChecker: permissionChecker
            ),
            featureAccessProvider: featureAccessProvider,
            recoveryAccessProvider: recoveryAccessProvider
        )
    }
}
