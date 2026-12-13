import Foundation

extension AutomationRule {
    var usesWindowFocusTrigger: Bool {
        guard case .windowFocused = trigger else {
            return false
        }

        return true
    }
}

extension Collection where Element == AutomationRule {
    var windowFocusRuleCount: Int {
        filter(\.usesWindowFocusTrigger).count
    }

    var enabledWindowFocusRuleCount: Int {
        filter { $0.isEnabled && $0.usesWindowFocusTrigger }.count
    }

    var requiresAccessibilityForWindowFocus: Bool {
        enabledWindowFocusRuleCount > 0
    }
}
