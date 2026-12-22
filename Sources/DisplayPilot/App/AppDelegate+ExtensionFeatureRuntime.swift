import Foundation

extension AppDelegate {
    func isExtensionFeatureEnabled(_ id: DisplayPilotExtensionID) -> Bool {
        isFeatureEnabled(.extensionFeature(id))
    }
}
