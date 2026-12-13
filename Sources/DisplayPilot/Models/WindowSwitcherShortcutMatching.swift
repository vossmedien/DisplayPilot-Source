import Carbon.HIToolbox
import CoreGraphics
import Foundation

struct WindowSwitcherShortcutMatch: Equatable, Sendable {
    let shortcut: WindowSwitcherShortcut
    let isReverse: Bool
}

enum WindowSwitcherShortcutMatcher {
    static func match(
        keyCode: UInt32,
        flags: CGEventFlags,
        settings: WindowSwitcherSettings
    ) -> WindowSwitcherShortcutMatch? {
        match(keyCode: keyCode, flags: flags, enabledShortcuts: settings.normalized().enabledShortcuts)
    }

    static func match(
        keyCode: UInt32,
        flags: CGEventFlags,
        enabledShortcuts shortcuts: [WindowSwitcherShortcut]
    ) -> WindowSwitcherShortcutMatch? {
        let exactMatch = shortcuts.first {
            $0.shortcut.keyCode == keyCode &&
                matchesExplicitModifiers(flags, carbonModifiers: $0.shortcut.modifiers)
        }
        if let exactMatch {
            return WindowSwitcherShortcutMatch(shortcut: exactMatch, isReverse: false)
        }

        let supplementalMatch = shortcuts.first {
            $0.shortcut.keyCode == keyCode &&
                matchesModifiers(flags, carbonModifiers: $0.shortcut.modifiers)
        }

        return supplementalMatch.map { shortcut in
            WindowSwitcherShortcutMatch(shortcut: shortcut, isReverse: true)
        }
    }

    static func containsRequiredModifiers(_ flags: CGEventFlags, carbonModifiers: UInt32) -> Bool {
        if carbonModifiers & UInt32(optionKey) != 0, !flags.contains(.maskAlternate) {
            return false
        }
        if carbonModifiers & UInt32(controlKey) != 0, !flags.contains(.maskControl) {
            return false
        }
        if carbonModifiers & UInt32(shiftKey) != 0, !flags.contains(.maskShift) {
            return false
        }
        if carbonModifiers & UInt32(cmdKey) != 0, !flags.contains(.maskCommand) {
            return false
        }
        return true
    }

    static func matchesModifiers(_ flags: CGEventFlags, carbonModifiers: UInt32) -> Bool {
        guard containsRequiredModifiers(flags, carbonModifiers: carbonModifiers) else {
            return false
        }

        if carbonModifiers & UInt32(optionKey) == 0, flags.contains(.maskAlternate) {
            return false
        }
        if carbonModifiers & UInt32(controlKey) == 0, flags.contains(.maskControl) {
            return false
        }
        if carbonModifiers & UInt32(cmdKey) == 0, flags.contains(.maskCommand) {
            return false
        }
        if carbonModifiers & UInt32(shiftKey) == 0,
           flags.contains(.maskShift),
           !allowsShiftSupplement(carbonModifiers: carbonModifiers) {
            return false
        }
        return true
    }

    static func matchesExplicitModifiers(_ flags: CGEventFlags, carbonModifiers: UInt32) -> Bool {
        modifierPresenceMatches(flags.contains(.maskAlternate), carbonModifiers & UInt32(optionKey) != 0) &&
            modifierPresenceMatches(flags.contains(.maskControl), carbonModifiers & UInt32(controlKey) != 0) &&
            modifierPresenceMatches(flags.contains(.maskCommand), carbonModifiers & UInt32(cmdKey) != 0) &&
            modifierPresenceMatches(flags.contains(.maskShift), carbonModifiers & UInt32(shiftKey) != 0)
    }

    private static func modifierPresenceMatches(_ flagIsPresent: Bool, _ modifierIsPresent: Bool) -> Bool {
        flagIsPresent == modifierIsPresent
    }

    private static func allowsShiftSupplement(carbonModifiers: UInt32) -> Bool {
        carbonModifiers & UInt32(shiftKey) == 0
    }
}
