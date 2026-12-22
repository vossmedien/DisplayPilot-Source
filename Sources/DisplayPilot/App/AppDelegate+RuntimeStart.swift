import Foundation

extension AppDelegate {
    /// Configures everything that listens globally. Runs once after launch, and
    /// again after unlock when the session gate was still closed at that time.
    func applyFeatureRuntime() {
        container.clipboardLibraryStore.featureAvailabilityDidChange()
        container.clipboardShelfStore.featureAvailabilityDidChange()
        AppVolumeStore.shared?.featureAvailabilityDidChange()
        guard sessionSecurityCoordinator?.requireSensitiveAction() == true else {
            shouldApplyFeatureRuntimeAfterSessionResume = true
            return
        }
        shouldApplyFeatureRuntimeAfterSessionResume = false
        configureHotKeys()
        configureAutomationHotKeys()
        configureFocusedMediaKeys()
        configureWindowDragSnap()
        configureWindowTabGroups()
        reconcileFeatureRuntime()
        Task { [weak self] in
            guard let self else { return }
            await container.extensionPlatformStore.start(reservedShortcuts: extensionReservedShortcuts())
        }
    }
}
