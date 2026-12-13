import Foundation

@MainActor
extension ExtensionPlatformStore {
    func setEnabled(_ isEnabled: Bool, extensionID: DisplayPilotExtensionID) {
        settingsStore.updateExtensionSettings(extensionID: extensionID) { $0.isEnabled = isEnabled }
    }

    func updateConfiguration(
        extensionID: DisplayPilotExtensionID,
        _ update: (inout [String: ExtensionValue]) -> Void
    ) {
        settingsStore.updateExtensionSettings(extensionID: extensionID) { state in
            update(&state.configuration)
        }
    }

    func setShortcut(_ shortcut: AppHotKey?, commandID: ExtensionCommandID, extensionID: DisplayPilotExtensionID) {
        settingsStore.updateExtensionSettings(extensionID: extensionID) { state in
            state.shortcutsByCommandID[commandID.rawValue] = shortcut
        }
    }

    func updateReservedShortcuts(_ shortcuts: Set<AppHotKey>) {
        reservedShortcuts = shortcuts
        configureHotKeys(reservedShortcuts: shortcuts)
    }
}
