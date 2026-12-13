import Foundation

@MainActor
protocol WorkspaceSceneAutomationControlling: AnyObject {
    var availableRuleIDs: Set<String> { get }
    var enabledStateByRuleID: [String: Bool] { get }
    func enableRules(_ ids: [String])
    func restoreRuleStates(_ states: [String: Bool])
    func areRulesEnabled(_ ids: [String]) -> Bool
}

enum WorkspaceSceneAutomationPolicy {
    static func allows(_ rule: AutomationRule) -> Bool {
        !rule.actions.contains { action in
            if case .runShellScript = action { return true }
            return false
        }
    }
}

extension AutomationStore: WorkspaceSceneAutomationControlling {
    var availableRuleIDs: Set<String> {
        Set(rules.filter(WorkspaceSceneAutomationPolicy.allows).map(\.id))
    }

    var enabledStateByRuleID: [String: Bool] {
        Dictionary(uniqueKeysWithValues: rules.map { ($0.id, $0.isEnabled) })
    }

    func enableRules(_ ids: [String]) {
        let selected = Set(ids)
        guard !selected.isEmpty, selected.isSubset(of: availableRuleIDs) else { return }
        for index in rules.indices where selected.contains(rules[index].id) {
            rules[index].isEnabled = true
        }
        persist()
    }

    func restoreRuleStates(_ states: [String: Bool]) {
        for index in rules.indices {
            guard let isEnabled = states[rules[index].id] else { continue }
            if isEnabled, !WorkspaceSceneAutomationPolicy.allows(rules[index]) { continue }
            rules[index].isEnabled = isEnabled
        }
        persist()
    }

    func areRulesEnabled(_ ids: [String]) -> Bool {
        let selected = Set(ids)
        return !selected.isEmpty && selected.isSubset(of: availableRuleIDs) && selected.allSatisfy { id in
            rules.first(where: { $0.id == id })?.isEnabled == true
        }
    }
}
