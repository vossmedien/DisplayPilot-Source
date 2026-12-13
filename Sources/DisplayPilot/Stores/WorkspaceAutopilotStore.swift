import Combine
import Foundation

@MainActor
final class WorkspaceAutopilotStore: ObservableObject {
    @Published var previewPlan: WorkspaceAutopilotPlan?
    @Published var stepResults: [WorkspaceAutopilotStepResult] = []
    @Published var isRunning = false
    @Published var progress = 0.0
    @Published var lastMessage: String?
    @Published var lastError: String?
    @Published var canUndo = false
    @Published var pipelinePhase: WorkspaceScenePipelinePhase?
    @Published var completion: WorkspaceSceneCompletion?

    let workspaceProfileStore: WorkspaceProfileStore
    let displayStore: DisplayStore
    let inputSwitchStore: InputSwitchStore
    let dimmingStore: DimmingStore
    let scalingStore: DisplayScalingStore
    let windowLayoutStore: WindowLayoutStore
    let windowRecoveryService: WindowRecoveryService
    let alwaysAwakeStore: AlwaysAwakeStore
    let windowSwitcherStore: WindowSwitcherStore
    let menuBarControlStore: MenuBarControlStore
    let settingsStore: DisplayPilotSettingsStore
    let privacyGuardStore: PrivacyGuardStore
    let applicationService: any WorkspaceApplicationControlling
    let automationClient: any WorkspaceSceneAutomationControlling
    let planner: WorkspaceAutopilotPlanner
    var featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    var featureMutationAccessProvider: DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    var featureRecoveryAccessProvider: DisplayPilotFeatureRuntimeAccessProvider = { _ in true }

    var undoSnapshot: WorkspaceAutopilotUndoSnapshot?
    var openedLaunchStepIDs = Set<String>()
    var launchBaselineStateByStepID: [String: WorkspaceApplicationRuntimeState] = [:]
    var relaunchedLaunchStepIDs = Set<String>()
    var appliedApplicationActionStepIDs = Set<String>()
    var applicationBaselineStateByStepID: [String: WorkspaceApplicationRuntimeState] = [:]
    var completedSafelyQuitStepIDs = Set<String>()
    var relaunchedApplicationActionStepIDs = Set<String>()
    var powerTargetStatesByStepID: [String: [String: DisplayPowerCommandState]] = [:]
    var powerRestoreStatesByStepID: [String: [String: DisplayPowerCommandState]] = [:]
    var inputRestoreSourceIDsByStepID: [String: [String: String]] = [:]
    var scalingRestoreValuesByStepID: [String: [String: String]] = [:]
    var brightnessRestoreValuesByStepID: [String: [String: Double]] = [:]
    var appliedStepIDs = Set<String>()
    var restoredStepIDs = Set<String>()
    var executionTask: Task<Void, Never>?
    var restorePlan: WorkspaceAutopilotPlan?
    var cancellationRequested = false
    var isRestoringScene = false
    var isSessionSecuritySuspended = false
    var featureRecoveryPermit: WorkspaceFeatureRecoveryPermit?

    init(
        workspaceProfileStore: WorkspaceProfileStore,
        displayStore: DisplayStore,
        inputSwitchStore: InputSwitchStore,
        dimmingStore: DimmingStore,
        scalingStore: DisplayScalingStore,
        windowLayoutStore: WindowLayoutStore,
        windowRecoveryService: WindowRecoveryService,
        alwaysAwakeStore: AlwaysAwakeStore,
        windowSwitcherStore: WindowSwitcherStore,
        menuBarControlStore: MenuBarControlStore,
        settingsStore: DisplayPilotSettingsStore,
        privacyGuardStore: PrivacyGuardStore,
        automationClient: any WorkspaceSceneAutomationControlling,
        applicationService: any WorkspaceApplicationControlling = WorkspaceApplicationService(),
        planner: WorkspaceAutopilotPlanner = WorkspaceAutopilotPlanner()
    ) {
        self.workspaceProfileStore = workspaceProfileStore
        self.displayStore = displayStore
        self.inputSwitchStore = inputSwitchStore
        self.dimmingStore = dimmingStore
        self.scalingStore = scalingStore
        self.windowLayoutStore = windowLayoutStore
        self.windowRecoveryService = windowRecoveryService
        self.alwaysAwakeStore = alwaysAwakeStore
        self.windowSwitcherStore = windowSwitcherStore
        self.menuBarControlStore = menuBarControlStore
        self.settingsStore = settingsStore
        self.privacyGuardStore = privacyGuardStore
        self.automationClient = automationClient
        self.applicationService = applicationService
        self.planner = planner
    }

    deinit {
        executionTask?.cancel()
        WorkspaceFeatureRecoveryPolicy.revoke(featureRecoveryPermit)
    }

    func prepare(_ profile: WorkspaceProfile) {
        guard !isRunning else { return }
        lastMessage = nil
        lastError = nil
        pipelinePhase = .plan
        completion = nil
        let planned = planner.plan(
            profile: profile,
            displayStore: displayStore,
            inputSwitchStore: inputSwitchStore,
            dimmingStore: dimmingStore,
            windowLayoutStore: windowLayoutStore,
            availableAutomationRuleIDs: automationClient.availableRuleIDs
        )
        previewPlan = WorkspaceFeatureAccessPolicy.applyingRuntimeAccess(
            to: planned,
            featureAccessProvider: featureAccessProvider,
            featureMutationAccessProvider: featureMutationAccessProvider
        )
        stepResults = previewPlan?.steps.map { step in
            let outcome: WorkspaceAutopilotStepOutcome = step.canExecute ? .pending : .skipped
            let message: String?
            if case .unavailable(let reason) = step.availability { message = reason } else { message = nil }
            return WorkspaceAutopilotStepResult(step: step, outcome: outcome, explanation: message)
        } ?? []
        progress = 0
    }

    func dismissPreview() {
        guard !isRunning else { return }
        previewPlan = nil
        if !canUndo { stepResults = [] }
        progress = 0
        pipelinePhase = nil
        completion = nil
    }

    func startPrepared(confirmsRiskyActions: Bool = false) {
        guard !isSessionSecuritySuspended,
              let plan = previewPlan,
              plan.canApply,
              !isRunning
        else { return }
        if plan.requiresConfirmation && !confirmsRiskyActions {
            lastError = L10n.string("workspace.autopilot.confirmRisky", "Riskante App-Aktionen müssen ausdrücklich bestätigt werden.")
            return
        }
        executionTask?.cancel()
        executionTask = Task { @MainActor [weak self] in
            await self?.execute(plan)
        }
    }

    @discardableResult
    func start(_ profile: WorkspaceProfile, confirmsRiskyActions: Bool = false) -> Bool {
        guard !isSessionSecuritySuspended else {
            lastError = L10n.string(
                "sessionSecurity.action.blocked",
                "Diese Aktion bleibt gesperrt, bis die Benutzersitzung wieder sicher aktiv ist."
            )
            return false
        }
        prepare(profile)
        guard let plan = previewPlan, plan.canApply else {
            lastError = L10n.string("workspace.autopilot.empty", "Dieses Workspace-Profil enthält keine anwendbaren Schritte.")
            return false
        }
        if plan.requiresConfirmation && !confirmsRiskyActions {
            lastError = L10n.string("workspace.autopilot.confirmRisky", "Riskante App-Aktionen müssen ausdrücklich bestätigt werden.")
            return false
        }
        startPrepared(confirmsRiskyActions: confirmsRiskyActions)
        return true
    }

}
