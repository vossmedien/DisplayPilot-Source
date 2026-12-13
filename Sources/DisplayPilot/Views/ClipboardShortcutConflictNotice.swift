import SwiftUI

struct ClipboardShortcutConflictNotice: View {
    @ObservedObject var settingsStore: DisplayPilotSettingsStore
    @ObservedObject var hotKeyStore: HotKeyStore
    @ObservedObject var automationStore: AutomationStore

    var body: some View {
        if let message {
            StatusMessageView(message: message, style: .warning)
        }
    }

    private var message: String? {
        let clipboardSettings = settingsStore.settings.clipboard
        guard clipboardSettings.isShelfEnabled else { return nil }
        let conflicts = ClipboardShortcutConflictPolicy.conflictingSources(
            for: clipboardSettings.shelfHotKey,
            among: registeredSources
        )
        guard !conflicts.isEmpty else { return nil }

        return L10n.format(
            "clipboard.settings.shelf.shortcutConflict",
            "Shortcut %@ wird bereits von %@ verwendet. Wähle eine andere Tastenkombination.",
            clipboardSettings.shelfHotKey.displayTitle,
            conflicts.map(\.title).joined(separator: ", ")
        )
    }

    private var registeredSources: [ClipboardShortcutRegistrationSource] {
        builtInSources + windowSwitcherSources + automationSources
    }

    private var builtInSources: [ClipboardShortcutRegistrationSource] {
        hotKeyStore.shortcutsByAction.compactMap { entry in
            if entry.action == .snapHUD,
               !settingsStore.settings.windowManagement.isSnapHUDEnabled {
                return nil
            }
            return ClipboardShortcutRegistrationSource(
                id: "builtIn.\(entry.action.rawValue)",
                title: entry.action.title,
                shortcut: entry.shortcut
            )
        }
    }

    private var windowSwitcherSources: [ClipboardShortcutRegistrationSource] {
        let settings = settingsStore.settings.windowSwitcher
        guard settings.isEnabled else { return [] }
        return settings.enabledShortcuts.map { entry in
            ClipboardShortcutRegistrationSource(
                id: "windowSwitcher.\(entry.id)",
                title: entry.name,
                shortcut: entry.shortcut
            )
        }
    }

    private var automationSources: [ClipboardShortcutRegistrationSource] {
        automationStore.shortcutRules.map { entry in
            ClipboardShortcutRegistrationSource(
                id: "automation.\(entry.rule.id)",
                title: L10n.format(
                    "clipboard.settings.shelf.automationSource",
                    "Automation „%@“",
                    entry.rule.name
                ),
                shortcut: entry.shortcut
            )
        }
    }
}
