import Foundation

@MainActor
extension AppDelegate {
    func configureFeatureSetup() {
        container.featureSetupWindowController.showIfNeeded()
    }
}
