import Foundation

extension DisplayPilotSettingsStore {
    func updateAdaptiveDisplaySettings(_ update: (inout AdaptiveDisplaySettings) -> Void) {
        mutateSettings {
            update(&$0.adaptiveDisplay)
            $0.adaptiveDisplay = $0.adaptiveDisplay.normalized()
        }
        persistDebounced()
    }
}
