import Foundation
import LicenseCore

extension AppDelegate {
    func isExtensionFeatureEnabled(_ id: DisplayPilotExtensionID) -> Bool {
        if id == .screenRecorder {
            guard container.commercialStateStore.allowsApplicationRuntime,
                  container.commercialStateStore.allows(.readExistingData)
            else { return false }
            return DisplayPilotFeatureCatalog.hasRuntimeAccess(
                .extensionFeature(id),
                settings: container.settingsStore.settings
            ) { [container] descriptor in
                container.commercialStateStore.featureAccessState(for: descriptor).isAllowed
            }
        }
        return isFeatureEnabled(.extensionFeature(id))
    }
}
