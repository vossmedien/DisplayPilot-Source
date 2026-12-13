import Foundation

extension AutomationStore {
    func selectRule(_ id: String?) {
        selectedRuleID = rule(withID: id)?.id ?? rules.first?.id
        clearStatus()
    }

    @discardableResult
    func updateRule(id: String, _ update: (inout AutomationRule) -> Void) -> Bool {
        guard let index = rules.firstIndex(where: { $0.id == id }) else {
            return false
        }

        update(&rules[index])
        rules[index].name = normalizedName(rules[index].name)
        rules[index].trigger = rules[index].trigger.normalizedSystemHealthValues
        rules[index].conditions = rules[index].conditions.map(\.normalizedSystemHealthValues)
        rules[index].debounceMilliseconds = min(max(rules[index].debounceMilliseconds, 0), 60_000)
        rules[index].cooldownMilliseconds = min(max(rules[index].cooldownMilliseconds, 0), 86_400_000)
        rules[index].normalizeSystemHealthRuntimePolicy()
        persist()
        return true
    }

    func updateSelectedRule(_ update: (inout AutomationRule) -> Void) {
        guard let selectedID = selectedRule?.id else {
            return
        }

        updateRule(id: selectedID, update)
    }

    func duplicateSelectedRule() {
        guard var rule = selectedRule else {
            return
        }

        rule.id = UUID().uuidString
        rule.name = L10n.format("automation.copyName", "%@ Kopie", rule.name)
        rule.isProtected = false
        rules.append(rule)
        selectedRuleID = rule.id
        clearStatus()
        persist()
    }

    func removeSelectedRule() {
        guard let selectedRule,
              !selectedRule.isProtected
        else {
            return
        }

        rules.removeAll { $0.id == selectedRule.id }
        selectedRuleID = rules.first?.id
        clearStatus()
        persist()
    }

    func setAdvancedModeEnabled(_ isEnabled: Bool) {
        advancedModeEnabled = isEnabled
        if !isEnabled { suspendForRuntimeAccess() }
        clearStatus()
        persist()
    }

    func exportRules(to url: URL) {
        do {
            try fileService.export(rules, to: url)
            lastMessage = L10n.plural(
                "automation.exported",
                count: rules.count,
                zero: "Keine Automationen exportiert.",
                one: "Eine Automation exportiert.",
                other: "%d Automationen exportiert."
            )
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func importRules(from url: URL) {
        do {
            let imported = try fileService.importRules(from: url)
            guard !imported.isEmpty else {
                lastError = L10n.string("automation.import.empty", "Die Datei enthält keine Automationen.")
                return
            }

            let importedRules = deduplicatedImportedRules(imported)
            rules.append(contentsOf: importedRules)
            selectedRuleID = importedRules.first?.id ?? selectedRuleID
            clearRuntimeState(for: importedRules)
            persist()
            lastMessage = L10n.plural(
                "automation.imported",
                count: importedRules.count,
                zero: "Keine Automationen importiert.",
                one: "Eine Automation importiert.",
                other: "%d Automationen importiert."
            )
            lastError = nil
        } catch {
            lastError = error.localizedDescription
        }
    }

    func addCondition(_ kind: AutomationConditionKind) {
        let condition = AutomationCondition.defaultCondition(for: kind)
        updateSelectedRule { rule in
            rule.conditions.append(condition)
        }
    }

    func updateCondition(at index: Int, to condition: AutomationCondition) {
        updateSelectedRule { rule in
            guard rule.conditions.indices.contains(index) else {
                return
            }
            rule.conditions[index] = condition
        }
    }

    func removeCondition(at index: Int) {
        updateSelectedRule { rule in
            guard rule.conditions.indices.contains(index) else {
                return
            }
            rule.conditions.remove(at: index)
        }
    }

    func addAction(_ kind: AutomationActionKind) {
        updateSelectedRule { rule in
            rule.actions.append(AutomationAction.defaultAction(for: kind))
        }
    }

    func updateAction(at index: Int, to action: AutomationAction) {
        updateSelectedRule { rule in
            guard rule.actions.indices.contains(index) else {
                return
            }
            rule.actions[index] = action
        }
    }

    func removeAction(at index: Int) {
        updateSelectedRule { rule in
            guard rule.actions.indices.contains(index) else {
                return
            }
            rule.actions.remove(at: index)
        }
    }

    private func normalizedName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            ? L10n.string("automation.unnamed", "Unbenannte Automation")
            : trimmed
    }

    private func deduplicatedImportedRules(_ imported: [AutomationRule]) -> [AutomationRule] {
        var existingIDs = Set(rules.map(\.id))
        return imported.map { rule in
            var next = rule
            if existingIDs.contains(next.id) {
                next.id = UUID().uuidString
                next.name = L10n.format("automation.importedCopyName", "%@ Import", next.name)
            }
            next.name = normalizedName(next.name)
            next.isProtected = false
            next.trigger = next.trigger.normalizedSystemHealthValues
            next.conditions = next.conditions.map(\.normalizedSystemHealthValues)
            next.debounceMilliseconds = min(max(next.debounceMilliseconds, 0), 60_000)
            next.cooldownMilliseconds = min(max(next.cooldownMilliseconds, 0), 86_400_000)
            next.normalizeSystemHealthRuntimePolicy()
            existingIDs.insert(next.id)
            return next
        }
    }
}
