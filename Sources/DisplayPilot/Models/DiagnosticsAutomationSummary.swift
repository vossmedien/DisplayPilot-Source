import Foundation

struct DiagnosticsAutomationSummary: Codable, Equatable, Sendable {
    let ruleCount: Int
    let enabledRuleCount: Int
    let windowFocusRuleCount: Int
    let enabledWindowFocusRuleCount: Int
    let requiresAccessibilityForWindowFocus: Bool
    let advancedModeEnabled: Bool
    let selectedRuleID: String?

    init(
        ruleCount: Int,
        enabledRuleCount: Int,
        windowFocusRuleCount: Int = 0,
        enabledWindowFocusRuleCount: Int = 0,
        requiresAccessibilityForWindowFocus: Bool? = nil,
        advancedModeEnabled: Bool,
        selectedRuleID: String?
    ) {
        self.ruleCount = ruleCount
        self.enabledRuleCount = enabledRuleCount
        self.windowFocusRuleCount = windowFocusRuleCount
        self.enabledWindowFocusRuleCount = enabledWindowFocusRuleCount
        self.requiresAccessibilityForWindowFocus = requiresAccessibilityForWindowFocus
            ?? (enabledWindowFocusRuleCount > 0)
        self.advancedModeEnabled = advancedModeEnabled
        self.selectedRuleID = selectedRuleID
    }

    init(
        rules: [AutomationRule],
        advancedModeEnabled: Bool,
        selectedRuleID: String?
    ) {
        self.init(
            ruleCount: rules.count,
            enabledRuleCount: rules.filter(\.isEnabled).count,
            windowFocusRuleCount: rules.windowFocusRuleCount,
            enabledWindowFocusRuleCount: rules.enabledWindowFocusRuleCount,
            advancedModeEnabled: advancedModeEnabled,
            selectedRuleID: PrivacyRedactor.redactedOptionalStableIdentifier(selectedRuleID)
        )
    }

    private enum CodingKeys: String, CodingKey {
        case ruleCount
        case enabledRuleCount
        case windowFocusRuleCount
        case enabledWindowFocusRuleCount
        case requiresAccessibilityForWindowFocus
        case advancedModeEnabled
        case selectedRuleID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let enabledWindowFocusRuleCount = try container.decodeIfPresent(
            Int.self,
            forKey: .enabledWindowFocusRuleCount
        ) ?? 0

        self.init(
            ruleCount: try container.decode(Int.self, forKey: .ruleCount),
            enabledRuleCount: try container.decode(Int.self, forKey: .enabledRuleCount),
            windowFocusRuleCount: try container.decodeIfPresent(Int.self, forKey: .windowFocusRuleCount) ?? 0,
            enabledWindowFocusRuleCount: enabledWindowFocusRuleCount,
            requiresAccessibilityForWindowFocus: try container.decodeIfPresent(
                Bool.self,
                forKey: .requiresAccessibilityForWindowFocus
            ),
            advancedModeEnabled: try container.decode(Bool.self, forKey: .advancedModeEnabled),
            selectedRuleID: try container.decodeIfPresent(String.self, forKey: .selectedRuleID)
        )
    }
}
