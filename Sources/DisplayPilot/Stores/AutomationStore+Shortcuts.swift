import Foundation

extension AutomationStore {
    var shortcutRules: [(rule: AutomationRule, shortcut: AppHotKey)] {
        rules.compactMap { rule in
            guard rule.isEnabled,
                  case .shortcut(let shortcut) = rule.trigger
            else {
                return nil
            }

            return (rule, shortcut)
        }
    }

    func registrableShortcutRules(
        builtInHotKeys: [(action: HotKeyAction, shortcut: AppHotKey)]
    ) -> [(rule: AutomationRule, shortcut: AppHotKey)] {
        let conflictingShortcuts = Set(shortcutConflicts(builtInHotKeys: builtInHotKeys).map(\.shortcut))
        return shortcutRules.filter { !conflictingShortcuts.contains($0.shortcut) }
    }

    func shortcutConflicts(
        builtInHotKeys: [(action: HotKeyAction, shortcut: AppHotKey)]
    ) -> [AutomationShortcutConflict] {
        var buckets: [AppHotKey: ShortcutConflictBucket] = [:]

        for entry in builtInHotKeys {
            buckets[entry.shortcut, default: ShortcutConflictBucket()].builtInActions.append(entry.action)
        }

        for entry in shortcutRules {
            buckets[entry.shortcut, default: ShortcutConflictBucket()].rules.append(entry.rule)
        }

        return buckets.compactMap { shortcut, bucket in
            guard bucket.sourceCount > 1 else {
                return nil
            }

            return AutomationShortcutConflict(
                shortcut: shortcut,
                builtInActions: bucket.builtInActions,
                ruleIDs: bucket.rules.map(\.id),
                ruleNames: bucket.rules.map(\.name)
            )
        }
        .sorted { lhs, rhs in
            lhs.shortcut.displayTitle.localizedStandardCompare(rhs.shortcut.displayTitle) == .orderedAscending
        }
    }

private struct ShortcutConflictBucket {
    var builtInActions: [HotKeyAction] = []
    var rules: [AutomationRule] = []

    var sourceCount: Int {
        builtInActions.count + rules.count
    }
}
}
