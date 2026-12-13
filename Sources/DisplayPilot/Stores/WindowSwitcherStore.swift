import AppKit
import Combine
import Dispatch
import Foundation
import OSLog

@MainActor
final class WindowSwitcherStore: ObservableObject {
    static let shared = WindowSwitcherStore()
    static let logger = Logger(subsystem: "de.vossmedien.DisplayPilot", category: "WindowSwitcher")

    @Published var settings: WindowSwitcherSettings
    @Published var isPresented = false
    @Published var items: [WindowSwitcherItem] = []
    @Published var selectedIndex = 0
    @Published var searchQuery = ""
    @Published var previewsByItemID: [String: NSImage] = [:]
    @Published var lastError: String?
    @Published var lastMessage: String?
    @Published var exclusionNoticeMessage: String?
    @Published var isLoadingItems = false
    @Published private(set) var keyboardHealth = WindowSwitcherKeyboardHealth()
    var onSelectedItemFocused: ((WindowSwitcherItem) -> Void)?
    var onRequestTransientPresentation: (() -> Bool)?
    var onTransientDismissed: (() -> Void)?
    let presentationStore = WindowSwitcherPresentationStore()

    let settingsStore: DisplayPilotSettingsStore
    let indexer: WindowIndexing
    let fastIndexer: WindowSwitcherFastIndexing
    let enricher: WindowSwitcherEnriching
    let previewCapture: WindowPreviewCapturing
    let focuser: WindowFocusing
    let permissionChecker: PermissionChecking
    let secureInputChecker: any WindowSwitcherSecureInputChecking
    let windowLayoutStore: WindowLayoutStore
    let workspaceProfileStore: WorkspaceProfileStore
    let runtimeAccessProvider: @MainActor () -> Bool
    let windowManagementAccessProvider: @MainActor () -> Bool
    var previewTask: Task<Void, Never>?
    var activePreviewCaptureSignature: WindowSwitcherPreviewCaptureSignature?
    var previewCaptureGeneration = 0
    var previewRetryAttemptsByItemID: [String: Int] = [:]
    var itemLoadTask: Task<Void, Never>?
    var enrichmentTask: Task<Void, Never>?
    var windowLivenessTask: Task<Void, Never>?
    var activeShortcutScope: WindowSwitcherShortcutScope = .allWindows
    var warmedItems: [WindowSwitcherItem] = []
    var warmedItemsCapturedAt: Date?
    var warmedItemsAreAuthoritative = false
    var pendingAdvanceOffset = 0
    var commitsSelectionWhenReady = false
    var previewCellsByItemID: [String: WindowSwitcherPreviewCellModel] = [:]
    let previewCache: WindowSwitcherPreviewCache
    var presentationStability = WindowSwitcherPresentationStability()
    var privacyGuardSettings: PrivacyGuardSettings
    var lastLivePreviewPermission = false
    var memoryPressureSource: DispatchSourceMemoryPressure?
    var previewPresentationStartedAt: ContinuousClock.Instant?
    var didRecordVisiblePreviewLatency = false
    var excludedSessionWindows: Set<WindowSwitcherSessionWindowIdentity> = []
    var exclusionContext: WindowSwitcherExclusionContext
    var exclusionGeneration = 0
    var pendingExclusionUndo: WindowSwitcherExclusionUndo?
    var onRequestKeyboardHealthRefresh: (() -> WindowSwitcherKeyboardHealth)?
    var isSessionSecuritySuspended = false

    private var cancellables: Set<AnyCancellable> = []
    var lifecycleCancellables: Set<AnyCancellable> = []

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        indexer: WindowIndexing? = nil,
        fastIndexer: WindowSwitcherFastIndexing? = nil,
        enricher: WindowSwitcherEnriching? = nil,
        previewCapture: WindowPreviewCapturing? = nil,
        focuser: WindowFocusing? = nil,
        permissionChecker: PermissionChecking = SystemPermissionChecker(),
        secureInputChecker: any WindowSwitcherSecureInputChecking = SystemWindowSwitcherSecureInputChecker(),
        windowLayoutStore: WindowLayoutStore = .shared,
        workspaceProfileStore: WorkspaceProfileStore = .shared,
        previewCache: WindowSwitcherPreviewCache = WindowSwitcherPreviewCache(),
        runtimeAccessProvider: @escaping @MainActor () -> Bool = { true },
        windowManagementAccessProvider: @escaping @MainActor () -> Bool = { true }
    ) {
        let normalizedSettings = settingsStore.settings.windowSwitcher.normalized()
        self.settingsStore = settingsStore
        self.settings = normalizedSettings
        self.exclusionContext = WindowSwitcherExclusionContext(
            settings: settingsStore.settings.windowSwitcher.exclusions
        )
        self.privacyGuardSettings = settingsStore.settings.privacyGuard
        self.permissionChecker = permissionChecker
        self.secureInputChecker = secureInputChecker
        self.keyboardHealth = WindowSwitcherKeyboardHealth(
            isConfiguredEnabled: normalizedSettings.isEnabled,
            secureInputEnabled: secureInputChecker.isSecureInputEnabled()
        )
        let defaultIndexer = WindowSwitcherIndexService(permissionChecker: permissionChecker)
        self.indexer = indexer ?? defaultIndexer
        if let fastIndexer {
            self.fastIndexer = fastIndexer
        } else if let indexer = indexer as? WindowSwitcherFastIndexing {
            self.fastIndexer = indexer
        } else {
            self.fastIndexer = WindowSwitcherFastIndexService()
        }
        if let enricher {
            self.enricher = enricher
        } else if let indexer = indexer as? WindowSwitcherEnriching {
            self.enricher = indexer
        } else {
            self.enricher = defaultIndexer
        }
        self.previewCapture = previewCapture ?? WindowSwitcherPreviewCaptureService(permissionChecker: permissionChecker)
        self.focuser = focuser ?? WindowSwitcherFocusService(permissionChecker: permissionChecker)
        self.windowLayoutStore = windowLayoutStore
        self.workspaceProfileStore = workspaceProfileStore
        self.previewCache = previewCache
        self.runtimeAccessProvider = runtimeAccessProvider
        self.windowManagementAccessProvider = windowManagementAccessProvider
        self.lastLivePreviewPermission = permissionChecker.isScreenRecordingTrusted(prompt: false)

        settingsStore.$settings
            .map(\.windowSwitcher)
            .removeDuplicates()
            .sink { [weak self] nextSettings in
                self?.applySettingsUpdate(nextSettings)
            }
            .store(in: &cancellables)

        settingsStore.$settings
            .map(\.privacyGuard)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] privacyGuardSettings in
                guard let self else { return }
                self.privacyGuardSettings = privacyGuardSettings
                self.purgeAllPreviews()
                self.refreshPresentationState()
            }
            .store(in: &cancellables)

        refreshPresentationState()
    }

    var hasLivePreviewPermission: Bool {
        lastLivePreviewPermission
    }

    var allowsRuntimeAction: Bool {
        settings.isEnabled && !isSessionSecuritySuspended && runtimeAccessProvider()
    }

    var allowsPresentedRuntimeAction: Bool {
        isPresented && allowsRuntimeAction
    }

    var allowsWindowManagementActions: Bool {
        windowManagementAccessProvider()
    }

    func isActionAvailable(_ action: WindowSwitcherAction) -> Bool {
        settings.isActionEnabled(action) &&
            (!action.requiresWindowManagementAccess || allowsWindowManagementActions)
    }

    func refreshFeatureAccess() {
        if isPresented {
            refreshPresentationState()
        }
    }

    func updateKeyboardHealth(_ health: WindowSwitcherKeyboardHealth) {
        keyboardHealth = health
    }

    func refreshKeyboardHealth() {
        if let onRequestKeyboardHealthRefresh {
            keyboardHealth = onRequestKeyboardHealthRefresh()
            return
        }

        keyboardHealth.isConfiguredEnabled = settings.isEnabled
        keyboardHealth.secureInputEnabled = secureInputChecker.isSecureInputEnabled()
    }

    func setSettings(_ settings: WindowSwitcherSettings) {
        settingsStore.setWindowSwitcherSettings(settings)
    }

    func requestScreenRecordingPermission() {
        _ = permissionChecker.isScreenRecordingTrusted(prompt: true)
        synchronizePreviewPermissionState()
    }

    func requestInputMonitoringPermission() {
        _ = permissionChecker.isInputMonitoringTrusted(prompt: true)
    }

    func handle(_ error: Error) {
        lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        DiagnosticsEventStore.shared.recordError(source: "WindowSwitcher", message: lastError)
    }
}
