import Carbon.HIToolbox
import Foundation

enum WindowSwitcherShortcutSuggestions {
    static func expandedShortcuts(
        _ shortcuts: [WindowSwitcherShortcut],
        targetCount: Int
    ) -> [WindowSwitcherShortcut] {
        let clampedCount = min(max(targetCount, 1), WindowSwitcherSettings.maximumShortcutCount)
        var next = shortcuts.isEmpty ? [.primary] : shortcuts
        if !next.contains(where: { $0.id == WindowSwitcherShortcut.primary.id }) {
            next.insert(.primary, at: 0)
        }
        next = Array(next.prefix(clampedCount))

        while next.count < clampedCount {
            let existingHotKeys = Set(next.map(\.shortcut))
            next.append(
                WindowSwitcherShortcut(
                    name: defaultName(for: next.count + 1),
                    shortcut: nextHotKey(excluding: existingHotKeys),
                    scope: .allWindows
                )
            )
        }

        return next
    }

    static func appendedShortcut(to shortcuts: [WindowSwitcherShortcut]) -> [WindowSwitcherShortcut] {
        expandedShortcuts(shortcuts, targetCount: shortcuts.count + 1)
    }

    static func defaultName(for position: Int) -> String {
        L10n.format("windowSwitcher.shortcut.defaultName", "Shortcut %d", position)
    }

    private static func nextHotKey(excluding existingHotKeys: Set<AppHotKey>) -> AppHotKey {
        suggestedHotKeys.first { !existingHotKeys.contains($0) } ?? fallbackHotKey(excluding: existingHotKeys)
    }

    private static func fallbackHotKey(excluding existingHotKeys: Set<AppHotKey>) -> AppHotKey {
        for key in numberKeys {
            let hotKey = AppHotKey(
                keyCode: key.code,
                modifiers: UInt32(controlKey | optionKey | cmdKey),
                keyLabel: key.label
            )
            if !existingHotKeys.contains(hotKey) {
                return hotKey
            }
        }

        return AppHotKey(keyCode: 48, modifiers: UInt32(controlKey | optionKey | cmdKey), keyLabel: "Tab")
    }

    private static let suggestedHotKeys: [AppHotKey] = [
        AppHotKey(keyCode: 48, modifiers: UInt32(controlKey | optionKey), keyLabel: "Tab"),
        AppHotKey(keyCode: 48, modifiers: UInt32(controlKey | optionKey | shiftKey), keyLabel: "Tab"),
        AppHotKey(keyCode: 48, modifiers: UInt32(controlKey | optionKey | cmdKey), keyLabel: "Tab"),
        AppHotKey(keyCode: 48, modifiers: UInt32(controlKey | optionKey | shiftKey | cmdKey), keyLabel: "Tab"),
        AppHotKey(keyCode: 48, modifiers: UInt32(optionKey | cmdKey), keyLabel: "Tab"),
        AppHotKey(keyCode: 48, modifiers: UInt32(optionKey | shiftKey | cmdKey), keyLabel: "Tab"),
        AppHotKey(keyCode: 48, modifiers: UInt32(controlKey | cmdKey), keyLabel: "Tab"),
        AppHotKey(keyCode: 48, modifiers: UInt32(controlKey | shiftKey | cmdKey), keyLabel: "Tab")
    ]

    private static let numberKeys: [(code: UInt32, label: String)] = [
        (18, "1"), (19, "2"), (20, "3"), (21, "4"), (23, "5"),
        (22, "6"), (26, "7"), (28, "8"), (25, "9")
    ]
}
