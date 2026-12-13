import Carbon.HIToolbox
import Foundation

struct DisplayPilotExtensionSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var schemaVersion: Int
    var shortcutsByCommandID: [String: AppHotKey]
    var quickActionCommandIDs: Set<String>
    var configuration: [String: ExtensionValue]
    var acceptedCapabilityDisclosureVersion: Int?

    init(
        isEnabled: Bool = false,
        schemaVersion: Int = 1,
        shortcutsByCommandID: [String: AppHotKey] = [:],
        quickActionCommandIDs: Set<String> = [],
        configuration: [String: ExtensionValue] = [:],
        acceptedCapabilityDisclosureVersion: Int? = nil
    ) {
        self.isEnabled = isEnabled
        self.schemaVersion = max(schemaVersion, 1)
        self.shortcutsByCommandID = shortcutsByCommandID
        self.quickActionCommandIDs = quickActionCommandIDs
        self.configuration = configuration
        self.acceptedCapabilityDisclosureVersion = acceptedCapabilityDisclosureVersion
    }

    func normalized() -> DisplayPilotExtensionSettings {
        var result = self
        result.schemaVersion = max(schemaVersion, 1)
        result.shortcutsByCommandID = Dictionary(uniqueKeysWithValues: shortcutsByCommandID
            .sorted(by: { $0.key < $1.key })
            .prefix(32)
            .map { (String($0.key.prefix(ExtensionPlatformLimits.maximumKeyCharacters)), $0.value) })
        result.quickActionCommandIDs = Set(quickActionCommandIDs
            .sorted()
            .prefix(16)
            .map { String($0.prefix(ExtensionPlatformLimits.maximumKeyCharacters)) })
        let configurationPairs = configuration
            .sorted(by: { $0.key < $1.key })
            .prefix(ExtensionPlatformLimits.maximumConfigurationEntries)
            .compactMap { key, value -> (String, ExtensionValue)? in
                let boundedKey = String(key.prefix(ExtensionPlatformLimits.maximumKeyCharacters))
                guard !boundedKey.isEmpty, let normalizedValue = value.normalized() else { return nil }
                return (boundedKey, normalizedValue)
            }
        result.configuration = Dictionary(uniqueKeysWithValues: configurationPairs)
        if let version = acceptedCapabilityDisclosureVersion {
            result.acceptedCapabilityDisclosureVersion = max(version, 1)
        }
        return result
    }
}

struct ExtensionPlatformSettings: Codable, Equatable, Sendable {
    var statesByExtensionID: [String: DisplayPilotExtensionSettings]

    init(statesByExtensionID: [String: DisplayPilotExtensionSettings] = [:]) {
        self.statesByExtensionID = statesByExtensionID
    }

    static func defaults() -> ExtensionPlatformSettings {
        ExtensionPlatformSettings(
            statesByExtensionID: Dictionary(uniqueKeysWithValues: BuiltInExtensionCatalog.descriptors.map { descriptor in
                let shortcuts = Dictionary(uniqueKeysWithValues: descriptor.commands.compactMap { command in
                    command.defaultShortcut.map { (command.id.rawValue, $0) }
                })
                let quickActions = Set(descriptor.commands.filter(\.exposesQuickAction).map(\.id.rawValue))
                return (
                    descriptor.id.rawValue,
                    DisplayPilotExtensionSettings(
                        isEnabled: descriptor.isEnabledByDefault,
                        schemaVersion: descriptor.schemaVersion,
                        shortcutsByCommandID: shortcuts,
                        quickActionCommandIDs: quickActions
                    )
                )
            })
        )
    }

    func normalized() -> ExtensionPlatformSettings {
        var result = ExtensionPlatformSettings.defaults()
        for (extensionID, state) in statesByExtensionID {
            let boundedID = String(extensionID.prefix(256))
            guard !boundedID.isEmpty else { continue }
            var normalizedState = state.normalized()
            if let descriptor = BuiltInExtensionCatalog.descriptor(id: DisplayPilotExtensionID(rawValue: boundedID)) {
                let previousExtensionSchemaVersion = normalizedState.schemaVersion
                let defaults = result.statesByExtensionID[boundedID] ?? DisplayPilotExtensionSettings()
                if descriptor.id == .screenRecorder,
                   previousExtensionSchemaVersion < 3,
                   normalizedState.isEnabled {
                    // Schema 3 adds global lifecycle shortcuts. Require the
                    // updated disclosure before those listeners can start;
                    // projects and every other persisted setting stay intact.
                    normalizedState.isEnabled = false
                    normalizedState.acceptedCapabilityDisclosureVersion = nil
                }
                for command in descriptor.commands where normalizedState.shortcutsByCommandID[command.id.rawValue] == nil {
                    normalizedState.shortcutsByCommandID[command.id.rawValue] = defaults.shortcutsByCommandID[command.id.rawValue]
                }
                normalizedState.schemaVersion = descriptor.schemaVersion
            }
            result.statesByExtensionID[boundedID] = normalizedState
        }
        return result
    }

    func state(for extensionID: DisplayPilotExtensionID) -> DisplayPilotExtensionSettings {
        statesByExtensionID[extensionID.rawValue] ?? DisplayPilotExtensionSettings()
    }

    mutating func migrateTemporaryShortcuts() {
        replaceShortcut(
            extensionID: .colorSampler,
            commandID: .pickColor,
            old: AppHotKey(
                keyCode: 8,
                modifiers: UInt32(controlKey | optionKey | cmdKey),
                keyLabel: "C"
            )
        )
        replaceShortcut(
            extensionID: .screenTextCapture,
            commandID: .captureText,
            old: AppHotKey(
                keyCode: 31,
                modifiers: UInt32(controlKey | optionKey | cmdKey),
                keyLabel: "O"
            )
        )
    }

    mutating func migrateRecorderShortcutDefault() {
        replaceShortcut(
            extensionID: .screenRecorder,
            commandID: .openRecorder,
            old: AppHotKey(
                keyCode: 15,
                modifiers: UInt32(controlKey | optionKey | cmdKey),
                keyLabel: "R"
            )
        )
    }

    private mutating func replaceShortcut(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID,
        old: AppHotKey
    ) {
        guard var state = statesByExtensionID[extensionID.rawValue],
              state.shortcutsByCommandID[commandID.rawValue] == old,
              let replacement = BuiltInExtensionCatalog.descriptor(id: extensionID)?
                .commands.first(where: { $0.id == commandID })?.defaultShortcut
        else { return }
        state.shortcutsByCommandID[commandID.rawValue] = replacement
        statesByExtensionID[extensionID.rawValue] = state
    }
}
