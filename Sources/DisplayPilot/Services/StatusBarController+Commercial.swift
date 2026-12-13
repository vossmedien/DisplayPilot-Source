import Foundation

@MainActor
extension StatusBarController {
    func productActionsAreAvailableOrLicenseIsPresented() -> Bool {
        guard commercialStateStore.allowsApplicationRuntime else {
            settingsWindowController.show(section: .license)
            return false
        }
        return true
    }
}
