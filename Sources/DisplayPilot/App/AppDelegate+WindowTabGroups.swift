import Foundation

extension AppDelegate {
    func configureWindowTabGroups() {
        let recorder = container.extensionPlatformStore.screenRecorderController.store
        let hasProductAccess = requireCommercialProductAccess(presentLicense: false)
        let featuresAreEnabled = isCoreFeatureEnabled(.windowManagement)
            && isCoreFeatureEnabled(.windowTabGroups)
        let hasSensitiveRuntimeInterlock = container.privacyGuardStore.isPresentationModeActive
            || recorder.sessionState.isCapturing
            || recorder.exportStore.hasActiveWork
        guard allowsSessionSensitiveActions,
              hasProductAccess,
              featuresAreEnabled,
              !hasSensitiveRuntimeInterlock
        else {
            let revealsWindows = allowsSessionSensitiveActions
                && !hasSensitiveRuntimeInterlock
                && (!hasProductAccess || !featuresAreEnabled)
            windowTabGroupCoordinator?.stop(revealsWindows: revealsWindows)
            return
        }
        container.windowTabGroupStore.reloadFromSettings()
        windowTabGroupCoordinator?.reconcileConfiguration()
    }
}
