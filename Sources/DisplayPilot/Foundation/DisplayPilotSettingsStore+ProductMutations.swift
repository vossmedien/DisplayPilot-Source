import Foundation


@MainActor
extension DisplayPilotSettingsStore {
    func setFeatureOverride(_ enabled: Bool, for featureID: DisplayPilotFeatureID) {
        mutateSettings { settings in
            settings.featureOverridesByID[featureID.rawValue] = enabled
        }
        persistDebounced()
    }

    func setWindowManagementSettings(_ windowManagement: WindowManagementSettings) {
        mutateSettings { $0.windowManagement = windowManagement.normalized() }
        persistDebounced()
    }

    func setAppVolumeSettings(_ appVolume: AppVolumeSettings) {
        mutateSettings { $0.appVolume = appVolume.normalized() }
        persistDebounced()
    }

    func setMenuBarControlSettings(_ menuBarControl: MenuBarControlSettings) {
        mutateSettings { $0.menuBarControl = menuBarControl.normalized() }
        persistDebounced()
    }

    func updateMenuBarControlSettings(_ update: (inout MenuBarControlSettings) -> Void) {
        mutateSettings { settings in
            update(&settings.menuBarControl)
            settings.menuBarControl = settings.menuBarControl.normalized()
        }
        persistDebounced()
    }

    func setExtensionPlatformSettings(_ extensions: ExtensionPlatformSettings) {
        mutateSettings { $0.extensions = extensions.normalized() }
        persistDebounced()
    }

    func updateRecorderSettings(_ update: (inout RecorderProductSettings) -> Void) {
        mutateSettings { settings in
            update(&settings.recorder)
            settings.recorder = settings.recorder.normalized()
        }
        persistDebounced()
    }

    func updateSystemHealthSettings(_ update: (inout SystemHealthSettings) -> Void) {
        mutateSettings { settings in
            update(&settings.systemHealth)
            settings.systemHealth = settings.systemHealth.normalized()
        }
        persistDebounced()
    }

    func updateExtensionSettings(
        extensionID: DisplayPilotExtensionID,
        _ update: (inout DisplayPilotExtensionSettings) -> Void
    ) {
        mutateSettings { settings in
            var state = settings.extensions.state(for: extensionID)
            update(&state)
            settings.extensions.statesByExtensionID[extensionID.rawValue] = state.normalized()
            settings.extensions = settings.extensions.normalized()
        }
        persistDebounced()
    }

    func applyBackupSettings(_ backup: DisplayPilotBackupSettings) {
        mutateSettings { $0 = $0.applyingBackup(backup, localDevice: localDevice) }
        persist()
    }
}

extension InputControlSettings {
    var secureValueFingerprint: [String] {
        [lgHost, lgClientKey, lgMACAddress]
    }
}
