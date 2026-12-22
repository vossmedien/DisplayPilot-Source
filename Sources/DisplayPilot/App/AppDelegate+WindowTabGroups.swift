import Foundation

extension AppDelegate {
    func configureWindowTabGroups() {
        let recorder = container.extensionPlatformStore.screenRecorderController.store
        let featuresAreEnabled = isCoreFeatureEnabled(.windowManagement)
            && isCoreFeatureEnabled(.windowTabGroups)
        let hasSensitiveRuntimeInterlock = container.privacyGuardStore.isPresentationModeActive
            || recorder.sessionState.isCapturing
            || recorder.exportStore.hasActiveWork
        guard allowsSessionSensitiveActions,
              featuresAreEnabled,
              !hasSensitiveRuntimeInterlock
        else {
            let revealsWindows = allowsSessionSensitiveActions
                && !hasSensitiveRuntimeInterlock
                && !featuresAreEnabled
            windowTabGroupCoordinator?.stop(revealsWindows: revealsWindows)
            return
        }
        container.windowTabGroupStore.reloadFromSettings()
        windowTabGroupCoordinator?.reconcileConfiguration()
    }
}
