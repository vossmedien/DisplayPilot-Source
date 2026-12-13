import Foundation

extension DisplayPilotSettings {
    func backupSettings() -> DisplayPilotBackupSettings {
        var portableClipboard = clipboard
        portableClipboard.pausedUntil = nil
        return DisplayPilotBackupSettings(
            displayNamesByPersistentID: displayNamesByPersistentID,
            visualBrightnessByDisplayID: visualBrightnessByDisplayID,
            followsFocusedDisplayForBrightnessKeys: followsFocusedDisplayForBrightnessKeys,
            followsFocusedDisplayForVolumeKeys: followsFocusedDisplayForVolumeKeys,
            showsExtendedResolutions: showsExtendedResolutions,
            hotKeys: hotKeys,
            inputRoutingProfiles: input.routingProfiles,
            power: DisplayPilotBackupPowerSettings(
                ultrawideUsesPhysicalPower: power.ultrawideUsesPhysicalPower,
                ultrawidePhysicalPowerStrategy: power.ultrawidePhysicalPowerStrategy,
                physicalPowerByDisplayID: power.physicalPowerByDisplayID
            ),
            alwaysAwake: alwaysAwake,
            workspaceProfiles: workspaceProfiles,
            activeWorkspaceProfileID: activeWorkspaceProfileID,
            windowLayoutSnapshots: windowLayoutSnapshots,
            selectedWindowLayoutSnapshotID: selectedWindowLayoutSnapshotID,
            windowLayoutSnapshotIDByDisplayTopology: windowLayoutSnapshotIDByDisplayTopology,
            automation: automation,
            setupAssistant: setupAssistant,
            windowSwitcher: windowSwitcher,
            windowManagement: windowManagement,
            menuBarControl: menuBarControl,
            clipboard: portableClipboard,
            privacyGuard: privacyGuard.sanitizedForImport(),
            commandPalette: commandPalette,
            adaptiveDisplay: adaptiveDisplay,
            recorder: recorder,
            systemHealth: systemHealth,
            extensions: extensions,
            featureOverridesByID: featureOverridesByID
        )
    }

    func applyingBackup(
        _ backup: DisplayPilotBackupSettings,
        localDevice: LocalDeviceIdentity
    ) -> DisplayPilotSettings {
        var next = self
        next.displayNamesByPersistentID = backup.displayNamesByPersistentID
        next.visualBrightnessByDisplayID = backup.visualBrightnessByDisplayID.mapValues { min(max($0, 0.0), 1.0) }
        next.followsFocusedDisplayForBrightnessKeys = backup.followsFocusedDisplayForBrightnessKeys
        next.followsFocusedDisplayForVolumeKeys = backup.followsFocusedDisplayForVolumeKeys
        next.showsExtendedResolutions = backup.showsExtendedResolutions
        next.hotKeys = backup.hotKeys
        next.input.routingProfiles = backup.inputRoutingProfiles
        next.power.ultrawideUsesPhysicalPower = backup.power.ultrawideUsesPhysicalPower
        next.power.ultrawidePhysicalPowerStrategy = backup.power.ultrawidePhysicalPowerStrategy
        next.power.physicalPowerByDisplayID = backup.power.physicalPowerByDisplayID
        next.alwaysAwake = backup.alwaysAwake
        next.workspaceProfiles = backup.workspaceProfiles
        next.activeWorkspaceProfileID = backup.activeWorkspaceProfileID
        next.windowLayoutSnapshots = backup.windowLayoutSnapshots
        next.selectedWindowLayoutSnapshotID = backup.selectedWindowLayoutSnapshotID
        next.windowLayoutSnapshotIDByDisplayTopology = backup.windowLayoutSnapshotIDByDisplayTopology ?? [:]
        next.automation = backup.automation
        next.setupAssistant = backup.setupAssistant
        next.featureSetup = nil
        next.windowSwitcher = backup.windowSwitcher
        next.windowManagement = backup.windowManagement ?? WindowManagementSettings()
        next.menuBarControl = backup.menuBarControl ?? MenuBarControlSettings()
        var importedClipboard = backup.clipboard ?? ClipboardSettings()
        importedClipboard.isEnabled = false
        importedClipboard.hasAcceptedPrivacyDisclosure = false
        importedClipboard.pausedUntil = nil
        importedClipboard.storesDetectedSecretsInProtectedVault = false
        next.clipboard = importedClipboard
        next.privacyGuard = (backup.privacyGuard ?? PrivacyGuardSettings()).sanitizedForImport()
        next.commandPalette = (backup.commandPalette ?? CommandPaletteSettings()).normalized()
        next.adaptiveDisplay = (backup.adaptiveDisplay ?? AdaptiveDisplaySettings()).normalized()
        next.recorder = (backup.recorder ?? RecorderProductSettings()).normalized()
        next.systemHealth = (backup.systemHealth ?? SystemHealthSettings()).normalized()
        var importedExtensions = (backup.extensions ?? .defaults()).normalized()
        for extensionID in importedExtensions.statesByExtensionID.keys {
            importedExtensions.statesByExtensionID[extensionID]?.isEnabled = false
            importedExtensions.statesByExtensionID[extensionID]?.acceptedCapabilityDisclosureVersion = nil
        }
        next.extensions = importedExtensions
        var importedFeatureOverrides = backup.featureOverridesByID ?? [:]
        if importedFeatureOverrides[DisplayPilotFeatureID.systemHealth.rawValue] == nil,
           backup.systemHealth?.isEnabled == true {
            importedFeatureOverrides[DisplayPilotFeatureID.systemHealth.rawValue] = true
        }
        next.featureOverridesByID = importedFeatureOverrides
        return next.normalized(localDevice: localDevice)
    }
}
