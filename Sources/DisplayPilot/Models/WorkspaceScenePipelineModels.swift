import Foundation

enum WorkspaceScenePipelinePhase: String, CaseIterable, Hashable, Sendable {
    case preflight
    case plan
    case apply
    case verify
    case retry
    case rollback
    case result
}

enum WorkspaceScenePreflightDecision: Equatable, Sendable {
    case ready(String, diagnostics: [String] = [])
    case unsupported(String, diagnostics: [String] = [])
    case denied(String, diagnostics: [String] = [])

    var explanation: String {
        switch self {
        case .ready(let value, _), .unsupported(let value, _), .denied(let value, _): value
        }
    }

    var diagnostics: [String] {
        switch self {
        case .ready(_, let values), .unsupported(_, let values), .denied(_, let values): values
        }
    }
}

enum WorkspaceSceneVerification: Equatable, Sendable {
    case verified(String, diagnostics: [String] = [])
    case mismatch(String, diagnostics: [String] = [])
    case unverifiable(String, diagnostics: [String] = [])

    var explanation: String {
        switch self {
        case .verified(let value, _), .mismatch(let value, _), .unverifiable(let value, _): value
        }
    }

    var diagnostics: [String] {
        switch self {
        case .verified(_, let values), .mismatch(_, let values), .unverifiable(_, let values): values
        }
    }

    var outcome: WorkspaceAutopilotStepOutcome {
        switch self {
        case .verified: .success
        case .mismatch, .unverifiable: .degraded
        }
    }
}

enum WorkspaceSceneRestoreResult: Equatable, Sendable {
    case restored(String, diagnostics: [String] = [])
    case degraded(String, diagnostics: [String] = [])

    var explanation: String {
        switch self {
        case .restored(let value, _), .degraded(let value, _): value
        }
    }

    var diagnostics: [String] {
        switch self {
        case .restored(_, let values), .degraded(_, let values): values
        }
    }

    var isComplete: Bool {
        if case .restored = self { return true }
        return false
    }
}

enum WorkspaceSceneCompletion: String, Equatable, Sendable {
    case success
    case degraded
    case failed
    case cancelled
    case rolledBack
    case restoreDegraded
}

struct WorkspaceScenePipelineUpdate: Equatable, Sendable {
    let stepID: String
    let outcome: WorkspaceAutopilotStepOutcome
    let explanation: String
    let diagnostics: [String]
    let incrementsAttempt: Bool
}

enum WorkspaceScenePipelineEvent: Equatable, Sendable {
    case phase(WorkspaceScenePipelinePhase)
    case step(WorkspaceScenePipelineUpdate)
    case progress(Double)
}

struct WorkspaceSceneRunReport: Equatable, Sendable {
    let completion: WorkspaceSceneCompletion
    let appliedStepIDs: [String]
    let retainedStepIDs: [String]
    let hadUnsupportedSteps: Bool
}

@MainActor
protocol WorkspaceScenePipelineClient: AnyObject {
    func preflight(_ step: WorkspaceAutopilotStep) async -> WorkspaceScenePreflightDecision
    func apply(_ step: WorkspaceAutopilotStep) async throws -> String?
    func verify(_ step: WorkspaceAutopilotStep) async -> WorkspaceSceneVerification
    func restore(_ step: WorkspaceAutopilotStep) async -> WorkspaceSceneRestoreResult
}
