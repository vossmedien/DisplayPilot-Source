import Foundation

@MainActor
extension DisplayPilotSettingsStore {
    func updateCommandPaletteSettings(_ update: (inout CommandPaletteSettings) -> Void) {
        mutateSettings {
            update(&$0.commandPalette)
            $0.commandPalette = $0.commandPalette.normalized()
        }
        persistDebounced()
    }
}
