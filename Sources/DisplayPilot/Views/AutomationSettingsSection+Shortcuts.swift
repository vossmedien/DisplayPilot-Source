import SwiftUI

extension AutomationSettingsSection {
    var shortcutConflicts: [AutomationShortcutConflict] {
        automationStore.shortcutConflicts(builtInHotKeys: hotKeyStore.shortcutsByAction)
    }

    var conflictingRuleIDs: Set<String> {
        Set(shortcutConflicts.flatMap(\.ruleIDs))
    }

    var shortcutConflictSummary: String {
        let details = shortcutConflicts
            .map { conflict in
                L10n.format(
                    "automation.shortcut.conflict.item",
                    "%@ (%d Quellen)",
                    conflict.shortcut.displayTitle,
                    conflict.sourceCount
                )
            }
            .joined(separator: " · ")

        return L10n.format(
            "automation.shortcut.conflict.summary",
            "%d aktive Shortcut-Konflikte: %@. Betroffene Automationen werden nicht registriert.",
            shortcutConflicts.count,
            details
        )
    }

    func shortcutConflict(for rule: AutomationRule) -> AutomationShortcutConflict? {
        shortcutConflicts.first { $0.ruleIDs.contains(rule.id) }
    }

    func shortcutConflictDetail(_ conflict: AutomationShortcutConflict) -> String {
        let sourceTitles = (conflict.builtInActions.map(\.title) + conflict.ruleNames).joined(separator: ", ")
        return L10n.format(
            "automation.shortcut.conflict.detail",
            "Shortcut %@ kollidiert mit: %@. Diese Automation wird erst registriert, wenn der Konflikt gelöst ist.",
            conflict.shortcut.displayTitle,
            sourceTitles
        )
    }
}
