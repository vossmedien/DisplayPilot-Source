import Foundation

extension AutomationStore {
    func addRule() {
        let rule = AutomationRule(
            name: L10n.string("automation.default.new", "Neue Automation"),
            isEnabled: false,
            trigger: .displaySetChanged,
            conditions: [.workspaceScope(.all)],
            actions: [.applyWorkspaceProfile(profileID: "workspace-local")],
            debounceMilliseconds: 1_000
        )
        rules.append(rule)
        selectedRuleID = rule.id
        clearStatus()
        persist()
    }

    func addWindowSnapShortcutTemplates() {
        addTemplates(
            AutomationRule.windowSnapShortcutTemplates(),
            alreadyAddedMessage: L10n.string(
                "automation.templates.windowSnap.alreadyAdded",
                "Fenster-Shortcut-Vorlagen sind bereits vorhanden."
            ),
            addedMessage: { count in
                L10n.format(
                    "automation.templates.windowSnap.added",
                    "%d Fenster-Shortcut-Vorlagen hinzugefügt.",
                    count
                )
            }
        )
    }

    func addWindowFocusAutomationTemplates() {
        addTemplates(
            AutomationRule.windowFocusAutomationTemplates(),
            alreadyAddedMessage: L10n.string(
                "automation.templates.windowFocus.alreadyAdded",
                "Fenster-Fokus-Vorlagen sind bereits vorhanden."
            ),
            addedMessage: { count in
                L10n.format(
                    "automation.templates.windowFocus.added",
                    "%d Fenster-Fokus-Vorlagen hinzugefügt.",
                    count
                )
            }
        )
    }

    func addWindowSnapPresetShortcutTemplate(for preset: WindowSnapPreset) {
        if let existing = rules.first(where: { $0.appliesWindowSnapPreset(preset.id) }) {
            selectedRuleID = existing.id
            lastMessage = L10n.format(
                "automation.templates.windowSnapPreset.alreadyAdded",
                "Shortcut-Automation für %@ ist bereits vorhanden.",
                preset.displayName
            )
            lastError = nil
            return
        }

        let shortcut = suggestedWindowSnapPresetShortcut()
        let template = AutomationRule.windowSnapPresetShortcutTemplate(preset: preset, shortcut: shortcut)
        rules.append(template)
        selectedRuleID = template.id
        clearRuntimeState(for: [template])
        persist()
        lastMessage = L10n.format(
            "automation.templates.windowSnapPreset.added",
            "Shortcut-Automation für %@ hinzugefügt.",
            preset.displayName
        )
        lastError = nil
    }

    func addWindowLayoutRestoreShortcutTemplate(for snapshot: WindowLayoutSnapshot) {
        if let existing = rules.first(where: { $0.restoresWindowLayout(snapshot.id) }) {
            selectedRuleID = existing.id
            lastMessage = L10n.format(
                "automation.templates.windowLayout.alreadyAdded",
                "Shortcut-Automation für %@ ist bereits vorhanden.",
                snapshot.name
            )
            lastError = nil
            return
        }

        let shortcut = suggestedWindowLayoutRestoreShortcut()
        let template = AutomationRule.windowLayoutRestoreShortcutTemplate(snapshot: snapshot, shortcut: shortcut)
        rules.append(template)
        selectedRuleID = template.id
        clearRuntimeState(for: [template])
        persist()
        lastMessage = L10n.format(
            "automation.templates.windowLayout.added",
            "Shortcut-Automation für %@ hinzugefügt.",
            snapshot.name
        )
        lastError = nil
    }

    func addWorkspaceAutomationTemplates() {
        addTemplates(
            AutomationRule.workspaceAutomationTemplates(),
            alreadyAddedMessage: L10n.string(
                "automation.templates.workspace.alreadyAdded",
                "Workspace-Automationsvorlagen sind bereits vorhanden."
            ),
            addedMessage: { count in
                L10n.format(
                    "automation.templates.workspace.added",
                    "%d Workspace-Automationsvorlagen hinzugefügt.",
                    count
                )
            }
        )
    }

    func addWorkspaceAutomationTemplates(for profile: WorkspaceProfile) {
        addTemplates(
            AutomationRule.workspaceAutomationTemplates(
                profileID: profile.id,
                profileName: profile.name,
                includesGeneralTemplates: false
            ),
            alreadyAddedMessage: L10n.format(
                "automation.templates.workspace.profileAlreadyAdded",
                "Automationsvorlagen für %@ sind bereits vorhanden.",
                profile.name
            ),
            addedMessage: { count in
                L10n.format(
                    "automation.templates.workspace.profileAdded",
                    "%d Automationsvorlagen für %@ hinzugefügt.",
                    count,
                    profile.name
                )
            }
        )
    }

    func addTemplates(
        _ templates: [AutomationRule],
        alreadyAddedMessage: String,
        addedMessage: (Int) -> String
    ) {
        let existingIDs = Set(rules.map(\.id))
        let missingTemplates = templates.filter { !existingIDs.contains($0.id) }

        guard !missingTemplates.isEmpty else {
            lastMessage = alreadyAddedMessage
            lastError = nil
            return
        }

        rules.append(contentsOf: missingTemplates)
        selectedRuleID = missingTemplates.first?.id
        clearRuntimeState(for: missingTemplates)
        persist()
        lastMessage = addedMessage(missingTemplates.count)
        lastError = nil
    }

    private func suggestedWindowSnapPresetShortcut() -> AppHotKey {
        suggestedShortcut(from: AppHotKey.customWindowSnapPresetCandidates)
    }

    private func suggestedWindowLayoutRestoreShortcut() -> AppHotKey {
        suggestedShortcut(from: AppHotKey.windowLayoutRestoreCandidates)
    }

    private func suggestedShortcut(from candidates: [AppHotKey]) -> AppHotKey {
        let usedShortcuts = Set(rules.compactMap { rule -> AppHotKey? in
            guard case .shortcut(let shortcut) = rule.trigger else {
                return nil
            }
            return shortcut
        })
        return candidates.first { !usedShortcuts.contains($0) } ?? candidates[0]
    }
}

private extension AutomationRule {
    func appliesWindowSnapPreset(_ presetID: String) -> Bool {
        actions.contains { action in
            if case .applyWindowSnapPreset(let actionPresetID) = action {
                return actionPresetID == presetID
            }
            return false
        }
    }

    func restoresWindowLayout(_ snapshotID: String) -> Bool {
        actions.contains { action in
            if case .restoreWindowLayout(let actionSnapshotID) = action {
                return actionSnapshotID == snapshotID
            }
            return false
        }
    }
}
