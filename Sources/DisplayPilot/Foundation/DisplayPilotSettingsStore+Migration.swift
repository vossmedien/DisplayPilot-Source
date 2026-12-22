import Foundation

@MainActor
extension DisplayPilotSettingsStore {
    static func load(
        defaults: UserDefaults,
        localDevice: LocalDeviceIdentity,
        decoder: JSONDecoder,
        secureStore: any SecureSettingsStoring
    ) -> DisplayPilotSettings {
        if let data = defaults.data(forKey: DefaultsKey.settings),
           let decoded = try? decoder.decode(DisplayPilotSettings.self, from: data) {
            var normalized = decoded.normalized(localDevice: localDevice)
            if decoded.schemaVersion < 7,
               normalized.windowSwitcher.importedAltTabPreferences == nil,
               let imported = AltTabPreferenceImporter().importFromInstalledPreferences(baseSettings: normalized.windowSwitcher) {
                normalized.windowSwitcher = imported.settings
            }
            hydrateSecureSettings(in: &normalized, secureStore: secureStore)
            return normalized
        }

        var migrated = DisplayPilotSettings.defaults(localDevice: localDevice)
        migrateDisplayNames(defaults: defaults, into: &migrated)
        migrateVisualBrightness(defaults: defaults, into: &migrated)
        migrated.followsFocusedDisplayForBrightnessKeys = defaults.bool(forKey: DefaultsKey.legacyFollowsFocusedDisplay)
        migrated.showsExtendedResolutions = defaults.bool(forKey: DefaultsKey.legacyShowsExtendedResolutions)

        for action in HotKeyAction.allCases {
            if let data = defaults.data(forKey: action.legacyDefaultsKey),
               let shortcut = try? decoder.decode(AppHotKey.self, from: data) {
                migrated.hotKeys[action.rawValue] = shortcut
            }
        }

        migrated.input = migrateInputSettings(defaults: defaults, localDevice: localDevice, decoder: decoder)
        migrated.power = migratePowerSettings(defaults: defaults)
        migrated.alwaysAwake.isEnabled = defaults.bool(forKey: DefaultsKey.legacyAlwaysAwakeEnabled)
        migrated.workspaceProfiles = WorkspaceProfile.defaultProfiles(
            localDeviceName: localDevice.name,
            inputProfiles: migrated.input.routingProfiles
        )
        if let imported = AltTabPreferenceImporter().importFromInstalledPreferences(baseSettings: migrated.windowSwitcher) {
            migrated.windowSwitcher = imported.settings
        }
        migrated.yieldQuickActionDefaultsToExisting(HotKeyAction.quickActionShortcuts)
        hydrateSecureSettings(in: &migrated, secureStore: secureStore)
        return migrated
    }

    static func migrateDisplayNames(defaults: UserDefaults, into settings: inout DisplayPilotSettings) {
        for identity in DisplayIdentity.known {
            guard let name = defaults.string(forKey: "\(DefaultsKey.legacyDisplayNamePrefix)\(identity.id)"),
                  !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            else {
                continue
            }

            settings.displayNamesByPersistentID[identity.id] = name
        }
    }

    static func migrateVisualBrightness(defaults: UserDefaults, into settings: inout DisplayPilotSettings) {
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix(DefaultsKey.legacyVisualBrightnessPrefix) {
            guard let brightness = value as? Double else {
                continue
            }

            let displayID = String(key.dropFirst(DefaultsKey.legacyVisualBrightnessPrefix.count))
            settings.visualBrightnessByDisplayID[displayID] = min(max(brightness, 0.0), 1.0)
        }
    }

    static func migrateInputSettings(
        defaults: UserDefaults,
        localDevice: LocalDeviceIdentity,
        decoder: JSONDecoder
    ) -> InputControlSettings {
        let routingProfiles: [InputRoutingProfile]
        if let data = defaults.data(forKey: DefaultsKey.legacyRoutingProfiles(localDeviceID: localDevice.identifier)),
           let decoded = try? decoder.decode([InputRoutingProfile].self, from: data) {
            routingProfiles = InputRoutingProfile.normalizedProfiles(
                decoded,
                localDeviceName: localDevice.name,
                removesGeneratedTemplates: true
            )
        } else {
            let localSourceIDs = defaults.dictionary(forKey: DefaultsKey.legacyLocalSourceIDs(localDeviceID: localDevice.identifier)) as? [String: String] ??
                InputRoutingProfile.defaultSourceIDs(role: .local)
            var migratedProfiles = InputRoutingProfile.defaultProfiles(
                localDeviceName: localDevice.name,
                localSourceIDByDeviceID: localSourceIDs
            )
            if let otherSourceIDs = defaults.dictionary(forKey: DefaultsKey.legacyOtherSourceIDs(localDeviceID: localDevice.identifier)) as? [String: String] {
                migratedProfiles.append(contentsOf: InputRoutingProfile.generatedTemplateProfiles(otherSourceIDByDeviceID: otherSourceIDs))
            }
            routingProfiles = migratedProfiles
        }

        return InputControlSettings(
            lgHost: defaults.string(forKey: DefaultsKey.legacyLGHost) ?? "",
            lgClientKey: defaults.string(forKey: DefaultsKey.legacyLGClientKey) ?? "",
            lgMACAddress: defaults.string(forKey: DefaultsKey.legacyLGMACAddress) ?? "",
            lgUsesSecureWebSocket: defaults.object(forKey: DefaultsKey.legacyLGUsesSecureWebSocket) as? Bool ?? true,
            routingProfiles: routingProfiles
        )
    }

    static func migratePowerSettings(defaults: UserDefaults) -> PowerControlSettings {
        let rawStates = defaults.dictionary(forKey: DefaultsKey.legacyPowerStateByTargetID) as? [String: String] ?? [:]
        let ultrawideUsesPhysicalPower = defaults.object(forKey: DefaultsKey.legacyUltrawideUsesPhysicalPower) as? Bool ?? false
        let ultrawidePhysicalPowerStrategy = DDCPhysicalPowerStrategy(
            rawValue: defaults.string(forKey: DefaultsKey.legacyUltrawidePhysicalPowerStrategy) ?? ""
        ) ?? .standby
        let physicalPowerByDisplayID = ultrawideUsesPhysicalPower
            ? [
                DisplayIdentity.ultrawide.id: DisplayPhysicalPowerSettings(
                    usesPhysicalPower: true,
                    strategy: ultrawidePhysicalPowerStrategy
                )
            ]
            : [:]

        return PowerControlSettings(
            ultrawideUsesPhysicalPower: ultrawideUsesPhysicalPower,
            ultrawidePhysicalPowerStrategy: ultrawidePhysicalPowerStrategy,
            physicalPowerByDisplayID: physicalPowerByDisplayID,
            stateByTargetID: rawStates.compactMapValues(DisplayPowerCommandState.init(rawValue:))
        )
    }
}
