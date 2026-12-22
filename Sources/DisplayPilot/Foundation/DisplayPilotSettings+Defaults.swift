import Foundation

extension DisplayPilotSettings {
    static func defaults(localDevice: LocalDeviceIdentity) -> DisplayPilotSettings {
        DisplayPilotSettings(
            schemaVersion: currentSchemaVersion,
            localDeviceIdentifier: localDevice.identifier,
            displayLayoutsByTopology: [:],
            hotKeys: Dictionary(
                uniqueKeysWithValues: HotKeyAction.allCases.map { action in
                    (action.rawValue, action.defaultShortcut)
                }
            ),
            input: InputControlSettings(),
            power: PowerControlSettings(),
            alwaysAwake: AlwaysAwakeSettings(),
            workspaceProfiles: WorkspaceProfile.defaultProfiles(
                localDeviceName: localDevice.name,
                inputProfiles: InputRoutingProfile.defaultProfiles(localDeviceName: localDevice.name)
            ),
            activeWorkspaceProfileID: nil,
            windowLayoutSnapshots: [],
            selectedWindowLayoutSnapshotID: nil,
            windowLayoutSnapshotIDByDisplayTopology: [:],
            automation: AutomationSettings(),
            setupAssistant: SetupAssistantSettings(),
            windowSwitcher: WindowSwitcherSettings(),
            windowManagement: WindowManagementSettings(),
            menuBarControl: MenuBarControlSettings(),
            clipboard: ClipboardSettings(),
            privacyGuard: PrivacyGuardSettings(),
            commandPalette: CommandPaletteSettings(),
            adaptiveDisplay: AdaptiveDisplaySettings(),
            recorder: RecorderProductSettings(),
            systemHealth: SystemHealthSettings(),
            extensions: .defaults(),
            featureOverridesByID: [:]
        )
    }

    func normalized(localDevice: LocalDeviceIdentity) -> DisplayPilotSettings {
        var normalized = self
        let previousSchemaVersion = normalized.schemaVersion
        normalized.schemaVersion = Self.currentSchemaVersion
        normalized.localDeviceIdentifier = localDevice.identifier
        normalized.windowSwitcher = normalized.windowSwitcher.normalized()
        normalized.windowManagement = normalized.windowManagement.normalized()
        normalized.windowLayoutSnapshots = normalized.windowLayoutSnapshots.map { snapshot in
            var snapshot = snapshot
            snapshot.windowTabGroups = snapshot.includesWindowTabGroups
                ? WindowManagementSettings(windowTabGroups: snapshot.windowTabGroups)
                    .normalized()
                    .windowTabGroups
                : []
            return snapshot
        }
        normalized.menuBarControl = normalized.menuBarControl.normalized()
        normalized.clipboard = normalized.clipboard.normalized()
        normalized.privacyGuard = normalized.privacyGuard.normalized()
        normalized.commandPalette = normalized.commandPalette.normalized()
        normalized.adaptiveDisplay = normalized.adaptiveDisplay.normalized()
        normalized.recorder = normalized.recorder.normalized()
        normalized.systemHealth = normalized.systemHealth.normalized()
        normalized.appVolume = normalized.appVolume.normalized()
        normalized.extensions = normalized.extensions.normalized()
        let overrideEntries = normalized.featureOverridesByID.compactMap { entry in
            let key = entry.key.trimmingCharacters(in: .whitespacesAndNewlines)
            return key.isEmpty || key.count > 256 ? nil : (rawKey: entry.key, key: key, value: entry.value)
        }
        normalized.featureOverridesByID = Dictionary(grouping: overrideEntries, by: { $0.key })
            .reduce(into: [:]) { result, group in
                let (key, entries) = group
                if let canonical = entries.first(where: { $0.rawKey == key }) {
                    result[key] = canonical.value
                } else if Set(entries.map(\.value)).count == 1 {
                    result[key] = entries[0].value
                }
            }

        if previousSchemaVersion < 45,
           normalized.featureOverridesByID[DisplayPilotFeatureID.systemHealth.rawValue] == nil,
           normalized.systemHealth.isEnabled {
            normalized.featureOverridesByID[DisplayPilotFeatureID.systemHealth.rawValue] = true
        }

        if previousSchemaVersion < 29 {
            normalized.extensions.migrateTemporaryShortcuts()
        }

        if previousSchemaVersion < 36 {
            normalized.extensions.migrateRecorderShortcutDefault()
        }

        if previousSchemaVersion < 25 {
            normalized.clipboard.isEnabled = false
            normalized.clipboard.hasAcceptedPrivacyDisclosure = false
        }

        if previousSchemaVersion < 15 {
            normalized.windowManagement.isDragToEdgeSnapEnabled = false
        }

        if previousSchemaVersion < 41 {
            normalized.windowManagement.isWindowTabGroupsEnabled = false
        }

        if previousSchemaVersion < 17 {
            normalized.windowSwitcher.filters.includesFocusedWindow = true
        }

        // Every action in this migration was added while the persisted settings
        // schema was still version 11. Restrict the default-set repair to that
        // legacy boundary so later user action-bar choices remain authoritative.
        if previousSchemaVersion < 12 {
            normalized.windowSwitcher.migrateSchema11DefaultActions()
        }

        let missingQuickActions = HotKeyAction.quickActionShortcuts.filter { normalized.hotKeys[$0.rawValue] == nil }
        for action in HotKeyAction.allCases where normalized.hotKeys[action.rawValue] == nil {
            normalized.hotKeys[action.rawValue] = action.defaultShortcut
        }
        normalized.yieldQuickActionDefaultsToExisting(missingQuickActions)

        normalized.input.routingProfiles = InputRoutingProfile.normalizedProfiles(
            normalized.input.routingProfiles,
            localDeviceName: localDevice.name,
            removesGeneratedTemplates: previousSchemaVersion < 5
        )

        if normalized.workspaceProfiles.isEmpty {
            normalized.workspaceProfiles = WorkspaceProfile.defaultProfiles(
                localDeviceName: localDevice.name,
                inputProfiles: normalized.input.routingProfiles
            )
        } else if previousSchemaVersion < 5 {
            normalized.workspaceProfiles.removeAll(where: \.isUnconfiguredGeneratedSecondaryWorkspace)
        }
        normalized.workspaceProfiles = normalized.workspaceProfiles.map { profile in
            var next = profile
            if next.systemImage == "laptopcomputer.and.display" {
                next.systemImage = "macbook"
            }
            next.scene = next.scene.normalized()
            return next
        }

        if let activeID = normalized.activeWorkspaceProfileID,
           !normalized.workspaceProfiles.contains(where: { $0.id == activeID }) {
            normalized.activeWorkspaceProfileID = nil
        }

        if let snapshotID = normalized.selectedWindowLayoutSnapshotID,
           !normalized.windowLayoutSnapshots.contains(where: { $0.id == snapshotID }) {
            normalized.selectedWindowLayoutSnapshotID = nil
        }

        let windowLayoutIDs = Set(normalized.windowLayoutSnapshots.map(\.id))
        normalized.windowLayoutSnapshotIDByDisplayTopology = normalized.windowLayoutSnapshotIDByDisplayTopology.filter {
            !$0.key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                windowLayoutIDs.contains($0.value)
        }

        if let selectedRuleID = normalized.automation.selectedRuleID,
           !normalized.automation.rules.contains(where: { $0.id == selectedRuleID }) {
            normalized.automation.selectedRuleID = normalized.automation.rules.first?.id
        }

        if previousSchemaVersion < 3, normalized.automation.rules.isEmpty {
            normalized.automation.rules = AutomationRule.defaultRules()
            normalized.automation.selectedRuleID = normalized.automation.rules.first?.id
        }

        if previousSchemaVersion < 4, normalized.power.ultrawideUsesPhysicalPower {
            normalized.power.physicalPowerByDisplayID[DisplayIdentity.ultrawide.id] = DisplayPhysicalPowerSettings(
                usesPhysicalPower: normalized.power.ultrawideUsesPhysicalPower,
                strategy: normalized.power.ultrawidePhysicalPowerStrategy
            )
        }

        normalized.automation.rules = normalized.automation.rules.map { rule in
            var next = rule
            next.name = next.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? L10n.string("automation.unnamed", "Unbenannte Automation")
                : next.name
            next.trigger = next.trigger.normalizedSystemHealthValues
            next.conditions = next.conditions.map(\.normalizedSystemHealthValues)
            next.debounceMilliseconds = min(max(next.debounceMilliseconds, 0), 60_000)
            next.cooldownMilliseconds = min(max(next.cooldownMilliseconds, 0), 86_400_000)
            next.normalizeSystemHealthRuntimePolicy()
            return next
        }

        return normalized
    }
}
