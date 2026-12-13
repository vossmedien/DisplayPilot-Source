import Foundation

@MainActor
extension AppContainer {
    static func makeExtensionPlatformStore(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        permissionChecker: any PermissionChecking,
        overlayCoordinator: TransientOverlayCoordinator,
        recorderProjectLibrary: RecorderProjectLibrary,
        commercialStateStore: CommercialStateStore
    ) -> ExtensionPlatformStore {
        ExtensionPlatformStore(
            settingsStore: settingsStore,
            repositoryProvider: repositoryProvider,
            permissionChecker: permissionChecker,
            overlayCoordinator: overlayCoordinator,
            recorderProjectLibrary: recorderProjectLibrary,
            productAccessProvider: { [weak commercialStateStore] capability in
                commercialStateStore?.allows(capability) ?? false
            },
            featureAccessProvider: { [weak commercialStateStore] descriptor in
                guard let commercialStateStore else { return false }
                return commercialStateStore.featureAccessState(
                    for: DisplayPilotFeatureCatalog.featureDescriptor(for: descriptor)
                ).isAllowed
            },
            clipboardFeatureRuntimeAccessProvider: makeClipboardFeatureRuntimeAccessProvider(
                settingsStore: settingsStore,
                commercialStateStore: commercialStateStore
            )
        )
    }
}
