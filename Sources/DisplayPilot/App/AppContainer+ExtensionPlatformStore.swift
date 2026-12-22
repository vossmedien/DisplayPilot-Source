import Foundation

@MainActor
extension AppContainer {
    static func makeExtensionPlatformStore(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        permissionChecker: any PermissionChecking,
        overlayCoordinator: TransientOverlayCoordinator,
        recorderProjectLibrary: RecorderProjectLibrary
    ) -> ExtensionPlatformStore {
        ExtensionPlatformStore(
            settingsStore: settingsStore,
            repositoryProvider: repositoryProvider,
            permissionChecker: permissionChecker,
            overlayCoordinator: overlayCoordinator,
            recorderProjectLibrary: recorderProjectLibrary,
            clipboardFeatureRuntimeAccessProvider: makeClipboardFeatureRuntimeAccessProvider(
                settingsStore: settingsStore
            )
        )
    }
}
