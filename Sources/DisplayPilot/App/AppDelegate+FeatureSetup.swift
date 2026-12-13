import Combine
import Foundation

@MainActor
extension AppDelegate {
    func configureFeatureSetup() {
        container.commercialStateStore.objectWillChange
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.container.featureSetupWindowController.showIfNeeded()
                }
            }
            .store(in: &cancellables)
        container.featureSetupWindowController.showIfNeeded()
    }
}
