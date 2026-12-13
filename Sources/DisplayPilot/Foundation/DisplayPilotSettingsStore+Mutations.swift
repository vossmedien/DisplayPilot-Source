import Foundation

@MainActor
extension DisplayPilotSettingsStore {
    func hotKey(for action: HotKeyAction) -> AppHotKey {
        settings.hotKeys[action.rawValue] ?? action.defaultShortcut
    }

    func setHotKey(_ shortcut: AppHotKey, for action: HotKeyAction) {
        mutateSettings { $0.hotKeys[action.rawValue] = shortcut }
        persist()
    }

    func restoreDefaultHotKeys() {
        mutateSettings { settings in
            for action in HotKeyAction.allCases {
                settings.hotKeys[action.rawValue] = action.defaultShortcut
            }
        }
        persist()
    }

    func setDisplayName(_ name: String?, forPersistentID persistentID: String) {
        let trimmed = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        mutateSettings { settings in
            if trimmed.isEmpty {
                settings.displayNamesByPersistentID.removeValue(forKey: persistentID)
            } else {
                settings.displayNamesByPersistentID[persistentID] = trimmed
            }
        }
        persistDebounced()
    }

    func resetDisplayNames(for persistentIDs: [String]) {
        mutateSettings { settings in
            for persistentID in persistentIDs {
                settings.displayNamesByPersistentID.removeValue(forKey: persistentID)
            }
        }
        persist()
    }

    func setVisualBrightness(_ brightness: Double, forDisplayID displayID: UInt32) {
        mutateSettings { settings in
            settings.visualBrightnessByDisplayID[String(displayID)] = min(max(brightness, 0.0), 1.0)
        }
        persistDebounced()
    }

    func clearVisualBrightness(forDisplayID displayID: UInt32) {
        mutateSettings { settings in
            settings.visualBrightnessByDisplayID.removeValue(forKey: String(displayID))
        }
        persist()
    }

    func setFollowsFocusedDisplayForBrightnessKeys(_ value: Bool) {
        mutateSettings { $0.followsFocusedDisplayForBrightnessKeys = value }
        persist()
    }

    func setFollowsFocusedDisplayForVolumeKeys(_ value: Bool) {
        mutateSettings { $0.followsFocusedDisplayForVolumeKeys = value }
        persist()
    }

    func setShowsExtendedResolutions(_ value: Bool) {
        mutateSettings { $0.showsExtendedResolutions = value }
        persist()
    }

    func setClipboardSettings(_ clipboard: ClipboardSettings) {
        mutateSettings { $0.clipboard = clipboard.normalized() }
        persist()
    }

    func updateClipboardSettings(_ update: (inout ClipboardSettings) -> Void) {
        let previous = settings.clipboard
        mutateSettings {
            update(&$0.clipboard)
            $0.clipboard = $0.clipboard.normalized()
        }
        let current = settings.clipboard
        if previous.isMCPEnabled && !current.isMCPEnabled
            || previous.canAccessHistory && !current.canAccessHistory {
            // Clipboard MCP runs in a separate process and reads the persisted
            // settings domain for every tool call. Closing either boundary must
            // be visible before this mutation returns.
            persist()
        } else {
            persistDebounced()
        }
    }

    func rememberDisplayLayout(_ layout: RememberedDisplayLayout) {
        mutateSettings { settings in
            settings.displayLayoutsByTopology[layout.topologyKey] = layout
        }
        persist()
    }

    func setInputSettings(_ input: InputControlSettings) {
        let previousSecureValues = settings.input.secureValueFingerprint
        mutateSettings { $0.input = input }
        input.secureValueFingerprint == previousSecureValues ? persistDebounced() : persist()
    }

    func updateInputSettings(_ update: (inout InputControlSettings) -> Void) {
        let previousSecureValues = settings.input.secureValueFingerprint
        mutateSettings { update(&$0.input) }
        settings.input.secureValueFingerprint == previousSecureValues ? persistDebounced() : persist()
    }

    func setPowerSettings(_ power: PowerControlSettings) {
        mutateSettings { $0.power = power }
        persistDebounced()
    }

    func updatePowerSettings(_ update: (inout PowerControlSettings) -> Void) {
        mutateSettings { update(&$0.power) }
        persistDebounced()
    }

    func setAlwaysAwakeEnabled(_ isEnabled: Bool) {
        mutateSettings { $0.alwaysAwake.isEnabled = isEnabled }
        persist()
    }

    func setAlwaysAwakeSettings(_ alwaysAwake: AlwaysAwakeSettings) {
        mutateSettings { $0.alwaysAwake = alwaysAwake }
        persist()
    }

    func setWorkspaceProfiles(_ profiles: [WorkspaceProfile], activeProfileID: String?) {
        mutateSettings {
            $0.workspaceProfiles = profiles
            $0.activeWorkspaceProfileID = activeProfileID
        }
        persist()
    }

    func setActiveWorkspaceProfileID(_ activeProfileID: String?) {
        mutateSettings { $0.activeWorkspaceProfileID = activeProfileID }
        persist()
    }

    func setWindowLayoutSnapshots(_ snapshots: [WindowLayoutSnapshot], selectedSnapshotID: String?) {
        let normalizedSnapshots = snapshots.map { snapshot in
            var snapshot = snapshot
            snapshot.windowTabGroups = snapshot.includesWindowTabGroups
                ? WindowManagementSettings(windowTabGroups: snapshot.windowTabGroups)
                    .normalized()
                    .windowTabGroups
                : []
            return snapshot
        }
        let validSnapshotIDs = Set(normalizedSnapshots.map(\.id))
        mutateSettings {
            $0.windowLayoutSnapshots = normalizedSnapshots
            $0.selectedWindowLayoutSnapshotID = selectedSnapshotID
            $0.windowLayoutSnapshotIDByDisplayTopology = $0.windowLayoutSnapshotIDByDisplayTopology.filter {
                validSnapshotIDs.contains($0.value)
            }
        }
        persist()
    }

    func setWindowLayoutSnapshot(_ snapshotID: String?, forDisplayTopology topologyKey: String) {
        mutateSettings { settings in
            if let snapshotID {
                settings.windowLayoutSnapshotIDByDisplayTopology[topologyKey] = snapshotID
            } else {
                settings.windowLayoutSnapshotIDByDisplayTopology.removeValue(forKey: topologyKey)
            }
        }
        persist()
    }

    func setAutomationSettings(_ automation: AutomationSettings) {
        mutateSettings { $0.automation = automation }
        persistDebounced()
    }

    func setSetupAssistantCompleted(_ isCompleted: Bool, completedAt: Date? = Date()) {
        mutateSettings {
            $0.setupAssistant = SetupAssistantSettings(
                isCompleted: isCompleted,
                completedAt: isCompleted ? completedAt : nil
            )
        }
        persist()
    }

    func setWindowSwitcherSettings(_ windowSwitcher: WindowSwitcherSettings) {
        mutateSettings { $0.windowSwitcher = windowSwitcher.normalized() }
        persistDebounced()
    }

    func updateWindowSwitcherSettings(_ update: (inout WindowSwitcherSettings) -> Void) {
        mutateSettings { settings in
            update(&settings.windowSwitcher)
            settings.windowSwitcher = settings.windowSwitcher.normalized()
        }
        persistDebounced()
    }

}
