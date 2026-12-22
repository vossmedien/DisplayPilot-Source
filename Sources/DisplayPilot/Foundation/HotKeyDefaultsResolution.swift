import Foundation

extension DisplayPilotSettings {
    /// Shortcuts added later never take a combination the user already uses.
    mutating func yieldQuickActionDefaultsToExisting(_ actions: [HotKeyAction]) {
        let added = Set(actions.map(\.rawValue))
        var claimed = Set(hotKeys.filter { !added.contains($0.key) }.values)
        claimed.formUnion(automation.rules.compactMap { rule in
            if case .shortcut(let shortcut) = rule.trigger { shortcut } else { nil }
        })
        claimed.insert(clipboard.shelfHotKey)
        claimed.formUnion(windowSwitcher.enabledShortcuts.map(\.shortcut))
        claimed.formUnion(extensions.statesByExtensionID.values.flatMap(\.shortcutsByCommandID.values))
        for action in actions {
            let shortcut = claimed.contains(action.defaultShortcut) ? .unassigned : action.defaultShortcut
            hotKeys[action.rawValue] = shortcut
        }
    }
}
