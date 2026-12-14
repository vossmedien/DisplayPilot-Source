import AppKit
import Combine
import Foundation

@MainActor
final class WindowLayoutStore: ObservableObject {
    static let shared = WindowLayoutStore()

    @Published var snapshots: [WindowLayoutSnapshot]
    @Published var customSnapPresets: [WindowSnapPreset]
    @Published var selectedSnapshotID: String?
    @Published var isWorking = false
    @Published var lastMessage: String?
    @Published var lastError: String?
    @Published var canUndoFocusedWindowChange: Bool
    @Published var focusedApplicationName: String?
    @Published var focusedApplicationBundleIdentifier: String?
    @Published var focusedWindowSpaceItems: [WindowSpaceTransferItem] = []
    /// Last automatic, topology-bound restore for the feedback HUD.
    @Published var lastAutoRestoreOutcome: WindowLayoutAutoRestoreOutcome?
    var lastAutoRestoredTopologyKey: String?
    /// Screen-configuration signature of the last automatic restore. A changed
    /// signature re-arms the restore even when a fast unplug/replug cycle never
    /// produced an observable intermediate topology.
    var lastAutoRestoredConfigurationSignature: String?
    var observedTopologyKey: String?
    var activeAutoRestoreTrigger: WindowLayoutAutoRestoreTrigger?
    /// Incremented on sleep and lock. A wake and the unlock that follows it in
    /// the same session must restore only once.
    var lifecycleGeneration: UInt64 = 0
    var lastAutoRestoredLifecycleGeneration: UInt64?
    var autoRestorePolicy = WindowLayoutAutoRestorePolicy.standard
    var autoRestoreTask: Task<Void, Never>?
    var autoRestoreGeneration: UInt64 = 0
    var focusedSpaceRefreshTask: Task<Void, Never>?
    var focusedActionTask: Task<Bool, Never>?
    var layoutRestoreTask: Task<Void, Never>?
    var layoutRestoreGeneration: UInt64 = 0
    var isSessionSecuritySuspended = false

    let settingsStore: DisplayPilotSettingsStore
    let service: WindowManaging
    let fileService: WindowLayoutFileService
    let featureAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    let recoveryAccessProvider: DisplayPilotFeatureRuntimeAccessProvider
    weak var windowTabGroupLayoutManager: (any WindowTabGroupLayoutManaging)?

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        service: WindowManaging = WindowRecoveryService.shared,
        fileService: WindowLayoutFileService = WindowLayoutFileService(),
        featureAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true },
        recoveryAccessProvider: @escaping DisplayPilotFeatureRuntimeAccessProvider = { _ in true }
    ) {
        self.settingsStore = settingsStore
        self.service = service
        self.fileService = fileService
        self.featureAccessProvider = featureAccessProvider
        self.recoveryAccessProvider = recoveryAccessProvider
        let initialSnapshots = settingsStore.settings.windowLayoutSnapshots
        self.snapshots = initialSnapshots
        self.customSnapPresets = settingsStore.settings.windowManagement.customSnapPresets
        self.selectedSnapshotID = settingsStore.settings.selectedWindowLayoutSnapshotID ?? initialSnapshots.first?.id
        self.canUndoFocusedWindowChange = service.canUndoFocusedWindowChange
        persist()
    }

    var selectedSnapshot: WindowLayoutSnapshot? {
        guard let selectedSnapshotID else {
            return snapshots.first
        }

        return snapshot(withID: selectedSnapshotID) ?? snapshots.first
    }

    func setWindowTabGroupLayoutManager(_ manager: any WindowTabGroupLayoutManaging) {
        windowTabGroupLayoutManager = manager
    }

    var hasAccessibilityPermission: Bool {
        service.hasAccessibilityPermission(prompt: false)
    }

    var canPerformWindowManagementActions: Bool {
        guard !isSessionSecuritySuspended else { return false }
        return featureAccessProvider(.windowManagement)
            || (
                WorkspaceFeatureRecoveryContext.permits(.windowManagement)
                    && recoveryAccessProvider(.windowManagement)
            )
    }

    var canPerformWindowLayoutActions: Bool {
        canPerformWindowManagementActions
            && (
                featureAccessProvider(.windowLayouts)
                    || (
                        WorkspaceFeatureRecoveryContext.permits(.windowLayouts)
                            && recoveryAccessProvider(.windowLayouts)
                    )
            )
    }

    @discardableResult
    func requireWindowManagementActionAccess() -> Bool {
        guard canPerformWindowManagementActions else {
            rejectUnavailableFeatureAction()
            return false
        }
        return true
    }

    @discardableResult
    func requireWindowLayoutActionAccess() -> Bool {
        guard canPerformWindowLayoutActions else {
            rejectUnavailableFeatureAction()
            return false
        }
        return true
    }

    func snapshot(withID id: String?) -> WindowLayoutSnapshot? {
        guard let id else {
            return nil
        }

        return snapshots.first { $0.id == id }
    }

    func selectSnapshot(_ id: String?) {
        selectedSnapshotID = snapshot(withID: id)?.id ?? snapshots.first?.id
        clearStatus()
        persist()
    }

    func requestAccessibilityPermission() {
        clearStatus()

        if service.hasAccessibilityPermission(prompt: true) {
            lastMessage = L10n.string(
                "windows.permission.ready",
                "Bedienungshilfen-Zugriff ist aktiv."
            )
        } else {
            lastError = WindowRecoveryError.accessibilityPermissionRequired.localizedDescription
        }
    }

    func clearStatus() {
        lastMessage = nil
        lastError = nil
    }

    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        cancelPendingLayoutRestore()
    }

    func resumeAfterSessionSecurity() {
        isSessionSecuritySuspended = false
    }

    func suspendForFeatureAccess() {
        cancelPendingLayoutRestore()
    }

    func cancelPendingLayoutRestore() {
        focusedActionTask?.cancel()
        focusedActionTask = nil
        windowTabGroupLayoutManager?.cancelPendingWindowLayoutRestore()
        cancelPendingAutoRestore()
        layoutRestoreGeneration &+= 1
        layoutRestoreTask?.cancel()
        layoutRestoreTask = nil
        isWorking = false
    }

    func rejectUnavailableFeatureAction() {
        lastMessage = nil
        lastError = L10n.string(
            "actions.feature.unavailable",
            "Diese Funktion ist derzeit nicht verfügbar."
        )
    }

    func reloadFromSettings() {
        snapshots = settingsStore.settings.windowLayoutSnapshots
        customSnapPresets = settingsStore.settings.windowManagement.customSnapPresets
        selectedSnapshotID = settingsStore.settings.selectedWindowLayoutSnapshotID ?? snapshots.first?.id
        clearStatus()
    }

    func beginWork() {
        isWorking = true
        lastMessage = nil
        lastError = nil
    }

    func persist() {
        settingsStore.setWindowLayoutSnapshots(snapshots, selectedSnapshotID: selectedSnapshotID)
    }

    func defaultSnapshotName() -> String {
        L10n.format("windows.layout.defaultName", "Layout %d", snapshots.count + 1)
    }

    func normalizedName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty
            ? L10n.string("windows.layout.untitled", "Fensterlayout")
            : trimmed
    }

    func refreshUndoState() {
        canUndoFocusedWindowChange = service.canUndoFocusedWindowChange
    }

}
