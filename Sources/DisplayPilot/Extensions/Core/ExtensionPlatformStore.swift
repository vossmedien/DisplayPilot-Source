import Combine
import Foundation
import LicenseCore

@MainActor
final class ExtensionPlatformStore: ObservableObject, ExtensionCommandRunning {
    @Published private(set) var descriptors = BuiltInExtensionCatalog.descriptors
    @Published var runtimeStates: [DisplayPilotExtensionID: DisplayPilotExtensionRuntimeState] = [:]
    @Published var executingExtensionIDs: Set<DisplayPilotExtensionID> = []
    @Published var shortcutConflicts: [ExtensionShortcutConflict] = []
    @Published var lastError: ExtensionPlatformPresentedError?
    @Published var recentColors: [SavedColor] = []
    @Published var colorPalettes: [ColorPalette] = []
    @Published var finderCutPasteIsArmed = false
    @Published private(set) var screenshotShortcutOverrideState: ScreenshotShortcutOverrideRuntimeState = .inactive

    let settingsStore: DisplayPilotSettingsStore
    let repositoryProvider: ClipboardRepositoryProvider
    let permissionChecker: any PermissionChecking
    let overlayCoordinator: TransientOverlayCoordinator
    let productAccessProvider: @MainActor (ProductCapability) -> Bool
    let featureAccessProvider: @MainActor (DisplayPilotExtensionDescriptor) -> Bool
    let clipboardFeatureRuntimeAccessProvider: ClipboardFeatureRuntimeAccessProvider
    let registry = DisplayPilotExtensionRegistry()
    let screenCaptureService: ExtensionScreenCaptureService
    let screenCaptureSessionSecurity: any ExtensionScreenCaptureSessionSecuring
    let colorSessionController: ColorSamplerSessionController
    let textSessionController: ScreenTextCaptureSessionController
    let screenRecorderController: ScreenRecorderWorkspaceController
    let screenshotSessionController: ScreenshotClipperSessionController
    let selectionPanelCache: ScreenSelectionPanelCache
    var lifecycle: ExtensionLifecycleManager?
    var hotKeyServices: [HotKeyService] = []
    var pausesAppShortcuts = false
    var hotKeyConfigurationSignature: String?
    var settingsCancellable: AnyCancellable?
    var settingsReconcileTask: Task<Void, Never>?
    var settingsReconcileGeneration: UInt64 = 0
    var observedEnabledExtensionIDs: Set<DisplayPilotExtensionID> = []
    var startupTask: Task<Void, Never>?
    var startupGeneration: UInt64 = 0
    var shutdownTask: Task<Void, Never>?
    var runtimeGeneration: UInt64 = 0
    var executionTokens: [DisplayPilotExtensionID: UUID] = [:]
    var isStarted = false
    var isStopping = false
    var wantsToRun = false
    var isSessionSecuritySuspended = false
    var resumesAfterSessionSecurity = false
    var activatesAfterSessionSecurity = false
    var sessionSecurityGeneration: UInt64 = 0
    var sessionSecurityCleanupStarted = false
    var sessionSecurityPurgeStarted = false
    var reservedShortcuts: Set<AppHotKey> = []
    var dataStore: (any ExtensionDataStoring)?

    init(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        permissionChecker: any PermissionChecking,
        overlayCoordinator: TransientOverlayCoordinator,
        recorderProjectLibrary: RecorderProjectLibrary = RecorderProjectLibrary(),
        productAccessProvider: @escaping @MainActor (ProductCapability) -> Bool = { _ in true },
        featureAccessProvider: @escaping @MainActor (DisplayPilotExtensionDescriptor) -> Bool = { _ in true },
        clipboardFeatureRuntimeAccessProvider: @escaping ClipboardFeatureRuntimeAccessProvider = { _ in true },
        screenCaptureSessionSecurity: (any ExtensionScreenCaptureSessionSecuring)? = nil
    ) {
        self.settingsStore = settingsStore
        self.repositoryProvider = repositoryProvider
        self.permissionChecker = permissionChecker
        self.overlayCoordinator = overlayCoordinator
        self.productAccessProvider = productAccessProvider
        self.featureAccessProvider = featureAccessProvider
        self.clipboardFeatureRuntimeAccessProvider = clipboardFeatureRuntimeAccessProvider

        let screenCapture = ExtensionScreenCaptureService(permissionChecker: permissionChecker)
        let selectionPanelCache = ScreenSelectionPanelCache()
        screenCaptureService = screenCapture
        self.screenCaptureSessionSecurity = screenCaptureSessionSecurity ?? screenCapture
        self.selectionPanelCache = selectionPanelCache
        colorSessionController = ColorSamplerSessionController(
            selectionCoordinator: ScreenSelectionCoordinator(panelCache: selectionPanelCache),
            samplingService: ScreenColorSamplingService(screenCapture: screenCapture)
        )
        textSessionController = ScreenTextCaptureSessionController(
            selectionCoordinator: ScreenSelectionCoordinator(panelCache: selectionPanelCache),
            screenCapture: screenCapture
        )
        screenRecorderController = ScreenRecorderWorkspaceController(
            settingsStore: settingsStore,
            selectionCoordinator: ScreenSelectionCoordinator(panelCache: selectionPanelCache),
            projectLibrary: recorderProjectLibrary,
            productAccessProvider: productAccessProvider
        )
        screenshotSessionController = ScreenshotClipperSessionController(
            selectionCoordinator: ScreenSelectionCoordinator(panelCache: selectionPanelCache),
            screenCapture: screenCapture,
            permissionChecker: permissionChecker
        )
    }

    func start(reservedShortcuts: Set<AppHotKey> = []) async {
        wantsToRun = true
        guard !isSessionSecuritySuspended else { return }
        self.reservedShortcuts = reservedShortcuts
        guard !isStopping else { return }
        guard !isStarted else {
            await reconcile()
            return
        }

        if let startupTask {
            await startupTask.value
            return
        }

        startupGeneration &+= 1
        let generation = startupGeneration
        let startupTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performStart()
        }
        self.startupTask = startupTask
        await startupTask.value
        if generation == startupGeneration { self.startupTask = nil }
    }

    private func performStart() async {
        var candidateDataStore: (any ExtensionDataStoring)?
        do {
            let locations = try ExtensionDataStorageLocations.applicationSupport()
            let dataStore = EncryptedExtensionDataStore(locations: locations)
            candidateDataStore = dataStore
            // A failed or previously stopped startup must never leave a partial
            // built-in catalog behind for the next runtime activation.
            await registry.removeAll()
            try Task.checkCancellation()
            try await registerBuiltInExtensions()
            try Task.checkCancellation()
            guard !isSessionSecuritySuspended, wantsToRun else { throw CancellationError() }
            self.dataStore = dataStore
            lifecycle = ExtensionLifecycleManager(registry: registry) { [weak self] descriptor in
                guard let self else { throw DisplayPilotExtensionError.unavailable(descriptor.id) }
                return await self.makeContext(descriptor: descriptor, dataStore: dataStore)
            }
            registerOverlayCancellation()
            isStarted = true
            installSettingsObserver()
            await reconcile()
            try Task.checkCancellation()
            guard !isSessionSecuritySuspended, wantsToRun else { throw CancellationError() }
        } catch is CancellationError {
            await cleanUpFailedStart(candidateDataStore: candidateDataStore)
        } catch {
            await cleanUpFailedStart(candidateDataStore: candidateDataStore)
            present(error: error, operation: "extension-platform-start")
        }
    }

    func clearError() {
        lastError = nil
    }

    func replaceShortcutConflicts(_ conflicts: [ExtensionShortcutConflict]) {
        shortcutConflicts = conflicts
    }

    func replacePresentedError(_ error: ExtensionPlatformPresentedError) {
        lastError = error
    }

    func replaceScreenshotShortcutOverrideState(_ state: ScreenshotShortcutOverrideRuntimeState) {
        screenshotShortcutOverrideState = state
    }

}
