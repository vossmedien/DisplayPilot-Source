import Foundation

struct ExtensionShortcutRegistration: Equatable, Sendable {
    let extensionID: DisplayPilotExtensionID
    let commandID: ExtensionCommandID
    let shortcut: AppHotKey
}

struct ExtensionShortcutPlan: Equatable, Sendable {
    var registrations: [ExtensionShortcutRegistration]
    var conflicts: [ExtensionShortcutConflict]
}

struct ExtensionShortcutCommand: Hashable, Sendable {
    let extensionID: DisplayPilotExtensionID
    let commandID: ExtensionCommandID
}

enum ExtensionShortcutPlanner {
    static func plan(
        descriptors: [DisplayPilotExtensionDescriptor],
        settings: ExtensionPlatformSettings,
        runtimeStates: [DisplayPilotExtensionID: DisplayPilotExtensionRuntimeState],
        reservedShortcuts: Set<AppHotKey>,
        eligibleCommands: Set<ExtensionShortcutCommand>? = nil
    ) -> ExtensionShortcutPlan {
        var owners: [AppHotKey: String] = Dictionary(uniqueKeysWithValues: reservedShortcuts.map { ($0, "built-in") })
        var registrations: [ExtensionShortcutRegistration] = []
        var conflicts: [ExtensionShortcutConflict] = []

        for descriptor in descriptors {
            let state = settings.state(for: descriptor.id)
            guard state.isEnabled,
                  isRegistrable(runtimeStates[descriptor.id])
            else { continue }
            for command in descriptor.commands {
                let route = ExtensionShortcutCommand(
                    extensionID: descriptor.id,
                    commandID: command.id
                )
                guard eligibleCommands?.contains(route) ?? true else { continue }
                guard let shortcut = state.shortcutsByCommandID[command.id.rawValue] else { continue }
                if let owner = owners[shortcut] {
                    conflicts.append(ExtensionShortcutConflict(
                        extensionID: descriptor.id,
                        commandID: command.id,
                        shortcut: shortcut,
                        conflictingOwner: owner
                    ))
                    continue
                }
                owners[shortcut] = "\(descriptor.id.rawValue).\(command.id.rawValue)"
                registrations.append(ExtensionShortcutRegistration(
                    extensionID: descriptor.id,
                    commandID: command.id,
                    shortcut: shortcut
                ))
            }
        }
        return ExtensionShortcutPlan(registrations: registrations, conflicts: conflicts)
    }

    private static func isRegistrable(_ state: DisplayPilotExtensionRuntimeState?) -> Bool {
        switch state {
        case nil, .starting, .active:
            true
        case .inactive, .permissionMissing, .failed:
            false
        }
    }
}
