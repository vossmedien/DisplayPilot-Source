import Foundation

extension AppDelegate {
    func configureWindowDragSnap() {
        guard allowsSessionSensitiveActions else {
            windowDragSnapService?.stop()
            return
        }
        guard requireCommercialProductAccess(presentLicense: false),
              isCoreFeatureEnabled(.windowManagement)
        else {
            windowDragSnapService?.stop()
            return
        }
        let settings = Self.windowDragSnapRuntimeSettings(
            container.settingsStore.settings.windowManagement,
            featureAccessProvider: { [weak self] id in
                self?.isCoreFeatureEnabled(id) == true
            }
        )
        windowDragSnapService?.update(settings: foregroundPause.applying(to: settings))
    }

    /// Filters the shared event-tap configuration without mutating the user's
    /// stored choices. Each independently licensed child must earn its own
    /// runtime access even though all four share one listener.
    static func windowDragSnapRuntimeSettings(
        _ settings: WindowManagementSettings,
        featureAccessProvider: (DisplayPilotFeatureID) -> Bool
    ) -> WindowManagementSettings {
        var runtime = settings
        runtime.isDragToEdgeSnapEnabled = settings.isDragToEdgeSnapEnabled &&
            featureAccessProvider(.windowDragSnap)
        runtime.isWindowActionClickEnabled = settings.isWindowActionClickEnabled &&
            featureAccessProvider(.windowTitleBarActions)
        runtime.isWindowShakeEnabled = settings.isWindowShakeEnabled &&
            featureAccessProvider(.windowShake)
        runtime.isWindowTabGroupsEnabled = settings.isWindowTabGroupsEnabled &&
            featureAccessProvider(.windowTabGroups)
        return runtime
    }
}
