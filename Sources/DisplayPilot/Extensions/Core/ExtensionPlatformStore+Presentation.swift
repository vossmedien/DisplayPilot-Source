import Foundation

@MainActor
extension ExtensionPlatformStore {
    func state(for extensionID: DisplayPilotExtensionID) -> DisplayPilotExtensionSettings {
        settingsStore.settings.extensions.state(for: extensionID)
    }

    func resetData(extensionID: DisplayPilotExtensionID) async {
        do {
            try await lifecycle?.resetData(extensionID: extensionID)
        } catch {
            present(error: error, operation: "extension-reset")
        }
    }
}
