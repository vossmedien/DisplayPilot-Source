import Foundation

@MainActor
extension DisplayPilotSettingsStore {
    func updatePrivacyGuardSettings(_ update: (inout PrivacyGuardSettings) -> Void) {
        mutateSettings {
            update(&$0.privacyGuard)
            $0.privacyGuard = $0.privacyGuard.normalized()
        }
        persistDebounced()
    }
}
