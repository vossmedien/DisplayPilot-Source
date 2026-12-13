import Foundation

enum WorkspaceAutopilotRisk: String, Codable, Sendable {
    case safe
    case attention
    case dangerous
}

enum WorkspaceAutopilotAvailability: Equatable, Sendable {
    case available
    case unavailable(String)
    case noChange
}

enum WorkspaceAutopilotOperation: Equatable, Sendable {
    case displayPreset(String)
    case inputRoute(String)
    case scaling([String: String])
    case brightness([String: Double])
    case power([String: DisplayPowerCommandState])
    case launch(WorkspaceLaunchItem)
    case windowLayout(String)
    case windowSwitcher(WorkspaceWindowSwitcherScope)
    case menuBar(MenuBarControlSettings)
    case clipboardRules([ClipboardAppRule])
    case presentation(WorkspacePresentationPreference, TimeInterval?)
    case alwaysAwake(Bool)
    case audioOutput(String)
    case appVolumes([AppVolumeAutomationCommand])
    case focusShortcut(String)
    case appAction(WorkspaceApplicationAction)
    case automationRules([String])
}

struct WorkspaceAutopilotStep: Identifiable, Equatable, Sendable {
    var id: String
    var title: String
    var explanation: String
    var systemImage: String
    var operation: WorkspaceAutopilotOperation
    var risk: WorkspaceAutopilotRisk
    var availability: WorkspaceAutopilotAvailability
    var diagnosticDetails: [String]

    var requiresConfirmation: Bool { risk == .dangerous && availability == .available }
    var canExecute: Bool { availability == .available }
}

struct WorkspaceAutopilotPlan: Identifiable, Equatable, Sendable {
    var id: String
    var profileID: String
    var profileName: String
    var createdAt: Date
    var steps: [WorkspaceAutopilotStep]

    var executableSteps: [WorkspaceAutopilotStep] { steps.filter(\.canExecute) }
    var unavailableSteps: [WorkspaceAutopilotStep] {
        steps.filter { if case .unavailable = $0.availability { return true }; return false }
    }
    var requiresConfirmation: Bool { steps.contains(where: \.requiresConfirmation) }
    var canApply: Bool { !executableSteps.isEmpty }
}

enum WorkspaceAutopilotStepOutcome: String, CaseIterable, Hashable, Sendable {
    case pending
    case running
    case success
    case degraded
    case skipped
    case failed

    func isRetryable(stepCanExecute: Bool) -> Bool {
        guard stepCanExecute else { return false }
        return switch self {
        case .failed, .degraded, .skipped: true
        case .pending, .running, .success: false
        }
    }
}

extension WorkspaceAutopilotStepOutcome: Codable {
    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self.migratedPersistedValue(value)
    }

    static func migratedPersistedValue(_ value: String) -> Self {
        switch value {
        case "succeeded": .success
        case "rolledBack": .degraded
        default: Self(rawValue: value) ?? .degraded
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

struct WorkspaceAutopilotStepResult: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var stepID: String
    var title: String
    var outcome: WorkspaceAutopilotStepOutcome
    var explanation: String
    var diagnosticDetails: [String]
    var attemptCount: Int

    init(
        step: WorkspaceAutopilotStep,
        outcome: WorkspaceAutopilotStepOutcome = .pending,
        explanation: String? = nil,
        diagnosticDetails: [String]? = nil,
        attemptCount: Int = 0
    ) {
        self.id = step.id
        self.stepID = step.id
        self.title = step.title
        self.outcome = outcome
        self.explanation = explanation ?? step.explanation
        self.diagnosticDetails = diagnosticDetails ?? step.diagnosticDetails
        self.attemptCount = attemptCount
    }

    private enum CodingKeys: String, CodingKey {
        case id, stepID, title, outcome, explanation, message, diagnosticDetails, attemptCount
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(String.self, forKey: .id)
            ?? container.decode(String.self, forKey: .stepID)
        stepID = try container.decodeIfPresent(String.self, forKey: .stepID) ?? id
        title = try container.decodeIfPresent(String.self, forKey: .title) ?? ""
        let persistedOutcome = try container.decode(String.self, forKey: .outcome)
        outcome = WorkspaceAutopilotStepOutcome.migratedPersistedValue(persistedOutcome)
        explanation = try container.decodeIfPresent(String.self, forKey: .explanation)
            ?? container.decodeIfPresent(String.self, forKey: .message)
            ?? ""
        diagnosticDetails = try container.decodeIfPresent([String].self, forKey: .diagnosticDetails) ?? []
        if WorkspaceAutopilotStepOutcome(rawValue: persistedOutcome) == nil {
            diagnosticDetails.append("persistedOutcome=\(persistedOutcome)")
        }
        attemptCount = max(try container.decodeIfPresent(Int.self, forKey: .attemptCount) ?? 0, 0)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(stepID, forKey: .stepID)
        try container.encode(title, forKey: .title)
        try container.encode(outcome, forKey: .outcome)
        try container.encode(explanation, forKey: .explanation)
        try container.encode(diagnosticDetails, forKey: .diagnosticDetails)
        try container.encode(attemptCount, forKey: .attemptCount)
    }
}
