import Combine
import Foundation

@MainActor
final class DisplayStore: ObservableObject {
    private struct PendingPresetRequest {
        let preset: DisplayPreset
        let completion: ((DisplayPilotActionResult) -> Void)?
    }

    static let shared = DisplayStore()

    @Published var snapshot: DisplaySnapshot = .empty
    @Published var isWorking = false
    @Published var lastMessage: String?
    @Published var lastError: String?

    var onLayoutChanged: (() -> Void)?

    let presets = DisplayPreset.all
    let displays = DisplayIdentity.known

    let displayController: DisplayControlling
    let settingsStore: DisplayPilotSettingsStore
    let featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    let recoveryAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    private var isFeatureRuntimeSuspended = false
    var isSessionSecuritySuspended = false
    private var pendingPresetRequests: [PendingPresetRequest] = []
    var pendingRefresh = false
    var lastDisplayLayoutTopologyKey: String?
    var pendingRememberedLayoutTopologyKey: String?
    var activeDisplayTask: Task<Void, Never>?
    var displayTaskGeneration: UInt64 = 0
    var activeDisplayTaskRequiresAccess = false
    var activeDisplayCompletion: ((DisplayPilotActionResult) -> Void)?

    init(
        displayController: DisplayControlling = NativeDisplayClient(),
        settingsStore: DisplayPilotSettingsStore = .shared,
        featureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true },
        recoveryAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.displayController = displayController
        self.settingsStore = settingsStore
        self.featureAccessProvider = featureAccessProvider
        self.recoveryAccessProvider = recoveryAccessProvider
    }

    func refresh() {
        if isWorking {
            pendingRefresh = true
            DisplayPilotLog.display.info("Queued display refresh while another display task is running")
            return
        }

        pendingRefresh = false
        runDisplayTask(capturesDisplayLayout: true, restoresRememberedLayout: true) { controller in
            try controller.snapshot()
        }
    }

    func apply(_ preset: DisplayPreset) {
        enqueuePreset(preset, completion: nil)
    }

    func applyAwaitingCompletion(_ preset: DisplayPreset) async -> DisplayPilotActionResult {
        await withCheckedContinuation { continuation in
            enqueuePreset(preset) { result in
                continuation.resume(returning: result)
            }
        }
    }

    private func enqueuePreset(
        _ preset: DisplayPreset,
        completion: ((DisplayPilotActionResult) -> Void)?
    ) {
        guard allowsDisplayControlActions else {
            rejectDisplayControlAction(completion: completion)
            return
        }
        if isWorking {
            pendingPresetRequests.append(PendingPresetRequest(preset: preset, completion: completion))
            DisplayPilotLog.display.info("Queued display apply while another display task is running")
            return
        }

        applyNow(preset, completion: completion)
    }

    private func applyNow(
        _ preset: DisplayPreset,
        completion: ((DisplayPilotActionResult) -> Void)?
    ) {
        DisplayPilotLog.display.info("Display apply requested")
        let rememberedLayouts = settingsStore.settings.displayLayoutsByTopology
        runDisplayTask(
            capturesDisplayLayout: false,
            restoresRememberedLayout: false,
            requiresDisplayControlAccess: true,
            successMessage: { snapshot in
                Self.successMessage(for: preset, snapshot: snapshot)
            },
            validationError: { snapshot in
                Self.validationError(for: preset, snapshot: snapshot)
            },
            completion: completion
        ) { controller in
            try Self.applyPreset(preset, controller: controller, rememberedLayouts: rememberedLayouts)
        }
    }

    func clearError() {
        lastError = nil
    }

    func clearStatus() {
        lastMessage = nil
        lastError = nil
    }

    func runPendingDisplayOperationIfNeeded() {
        if !pendingPresetRequests.isEmpty {
            let request = pendingPresetRequests.removeFirst()
            applyNow(request.preset, completion: request.completion)
            return
        }

        guard pendingRefresh else {
            return
        }

        pendingRefresh = false
        refresh()
    }

    var allowsDisplayControlActions: Bool {
        guard !isSessionSecuritySuspended else { return false }
        return (!isFeatureRuntimeSuspended && featureAccessProvider(.displayControl))
            || (
                WorkspaceFeatureRecoveryContext.permits(.displayControl)
                    && recoveryAccessProvider(.displayControl)
            )
    }

    func suspendForFeatureAccess() {
        isFeatureRuntimeSuspended = true
        cancelActiveDisplayMutation()
        let requests = pendingPresetRequests
        pendingPresetRequests.removeAll()
        requests.forEach { rejectDisplayControlAction(completion: $0.completion) }
    }

    func resumeAfterFeatureAccess() {
        isFeatureRuntimeSuspended = false
    }

    func beginSessionSecuritySuspension() {
        isSessionSecuritySuspended = true
        cancelActiveDisplayTaskForSessionSecurity()
        suspendForFeatureAccess()
    }

    func resumeAfterSessionSecurity() {
        isSessionSecuritySuspended = false
        resumeAfterFeatureAccess()
    }

    func rejectDisplayControlAction(
        completion: ((DisplayPilotActionResult) -> Void)?
    ) {
        let message = L10n.string(
            "actions.feature.unavailable",
            "Diese Funktion ist derzeit nicht verfügbar."
        )
        lastMessage = nil
        lastError = message
        completion?(.failure(message))
    }

    nonisolated private static func applyPreset(
        _ preset: DisplayPreset,
        controller: DisplayControlling,
        rememberedLayouts: [String: RememberedDisplayLayout]
    ) throws -> DisplaySnapshot {
        try controller.apply(preset, rememberedLayouts: rememberedLayouts)
        return try controller.snapshot()
    }

}
