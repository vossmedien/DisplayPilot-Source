import Combine
import Foundation

@MainActor
final class AutomationStore: ObservableObject {
    static let shared = AutomationStore()

    @Published var rules: [AutomationRule]
    @Published var selectedRuleID: String? {
        didSet {
            guard oldValue != selectedRuleID else {
                return
            }
            persist()
        }
    }
    @Published var advancedModeEnabled: Bool
    @Published var isRunning = false
    @Published var lastMessage: String?
    @Published var lastError: String?
    @Published var lastEventSummary: String?
    @Published var lastRunRuleID: String?

    let settingsStore: DisplayPilotSettingsStore
    let fileService: AutomationRuleFileService
    var lastRunByRuleID: [String: Date] = [:]
    var healthTriggerArmedByRuleID: [String: Bool] = [:]
    var commandTasksByID: [UUID: Task<Bool, Never>] = [:]
    var activeAutomationRunTask: Task<Void, Never>?
    var pendingRuns: [([AutomationRule], AutomationContext)] = []
    var currentRuleIDs = Set<String>()
    var automationRunGeneration: UInt64 = 0

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        fileService: AutomationRuleFileService = AutomationRuleFileService()
    ) {
        self.settingsStore = settingsStore
        self.fileService = fileService
        self.rules = settingsStore.settings.automation.rules
        self.selectedRuleID = settingsStore.settings.automation.selectedRuleID ?? settingsStore.settings.automation.rules.first?.id
        self.advancedModeEnabled = settingsStore.settings.automation.advancedModeEnabled
        persist()
    }

    var selectedRule: AutomationRule? {
        guard let selectedRuleID else {
            return rules.first
        }

        return rule(withID: selectedRuleID) ?? rules.first
    }

    var enabledRuleCount: Int {
        rules.filter(\.isEnabled).count
    }

    var isAdvancedModeEnabled: Bool {
        advancedModeEnabled
    }

    func rule(withID id: String?) -> AutomationRule? {
        guard let id else {
            return nil
        }

        return rules.first { $0.id == id }
    }

    func clearStatus() {
        lastMessage = nil
        lastError = nil
    }

    func reloadFromSettings() {
        rules = settingsStore.settings.automation.rules
        selectedRuleID = settingsStore.settings.automation.selectedRuleID ?? rules.first?.id
        advancedModeEnabled = settingsStore.settings.automation.advancedModeEnabled
        if !advancedModeEnabled { suspendForRuntimeAccess() }
        lastRunByRuleID = lastRunByRuleID.filter { entry in
            rules.contains { $0.id == entry.key }
        }
        healthTriggerArmedByRuleID = healthTriggerArmedByRuleID.filter { entry in
            rules.contains { $0.id == entry.key }
        }
        clearStatus()
    }

    func persist() {
        settingsStore.setAutomationSettings(
            AutomationSettings(
                rules: rules,
                selectedRuleID: selectedRuleID,
                advancedModeEnabled: advancedModeEnabled
            )
        )
    }

    func clearRuntimeState(for importedRules: [AutomationRule]) {
        for rule in importedRules {
            lastRunByRuleID.removeValue(forKey: rule.id)
            healthTriggerArmedByRuleID.removeValue(forKey: rule.id)
        }
    }
}

extension AutomationStore: AutomationManaging {}
