import AppKit
import Combine
import Foundation

@MainActor
final class ClipboardTextExpansionCoordinator: ObservableObject {
    @Published var state: ClipboardTextExpansionRuntimeState = .disabled
    @Published var enabledSnippetCount = 0
    @Published var lastError: String?

    let settingsStore: DisplayPilotSettingsStore
    let captureStore: ClipboardCaptureStore
    let repositoryProvider: ClipboardRepositoryProvider
    let permissionChecker: any PermissionChecking
    let securityChecker: any ClipboardTextExpansionSecurityChecking
    let poster: any ClipboardTextExpansionPosting
    let renderer: any ClipboardSnippetRendering
    let textExtractor: any ClipboardPlainTextExtracting
    var keyboardService: ClipboardTextExpansionKeyboardService?
    var snippetsByID: [String: ClipboardSnippet] = [:]
    var clipboardTexts: [String] = []
    var reloadTask: Task<Void, Never>?
    var contextTask: Task<Void, Never>?
    var expansionTask: Task<Void, Never>?
    var focusValidationTask: Task<Void, Never>?
    var applyTask: Task<Void, Never>?
    var focusMonitor: ClipboardTextExpansionFocusMonitor?
    var reloadGeneration = 0
    var lifecycleGeneration = 0
    var isRunning = false
    var isSuspended = false
    var cancellables: Set<AnyCancellable> = []

    init(
        settingsStore: DisplayPilotSettingsStore,
        captureStore: ClipboardCaptureStore,
        repositoryProvider: ClipboardRepositoryProvider,
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        securityChecker: any ClipboardTextExpansionSecurityChecking = NativeClipboardTextExpansionSecurityService(),
        poster: any ClipboardTextExpansionPosting = NativeClipboardTextExpansionPoster(),
        renderer: any ClipboardSnippetRendering = ClipboardSnippetTemplateRenderer(),
        textExtractor: any ClipboardPlainTextExtracting = ClipboardPlainTextExtractor()
    ) {
        self.settingsStore = settingsStore
        self.captureStore = captureStore
        self.repositoryProvider = repositoryProvider
        self.permissionChecker = permissionChecker
        self.securityChecker = securityChecker
        self.poster = poster
        self.renderer = renderer
        self.textExtractor = textExtractor
    }

    func start() {
        guard !isRunning else { return }
        isRunning = true
        lifecycleGeneration &+= 1
        settingsStore.$settings
            .map(\.clipboard)
            .removeDuplicates()
            .sink { [weak self] settings in self?.scheduleApply(settings) }
            .store(in: &cancellables)
        captureStore.$capturedItemCount
            .dropFirst()
            .sink { [weak self] _ in self?.scheduleClipboardContextRefresh() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .displayPilotClipboardSnippetsDidChange)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.reloadSnippetsAndContext() }
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.scheduleApplyFromCurrentSettings()
                }
            }
            .store(in: &cancellables)

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        workspaceCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.updateActiveApplication() }
            }
            .store(in: &cancellables)
    }

    func stop() {
        isRunning = false
        lifecycleGeneration &+= 1
        applyTask?.cancel()
        applyTask = nil
        cancellables.removeAll()
        cancelTasks()
        keyboardService?.stop()
        keyboardService = nil
        focusMonitor?.stop()
        focusMonitor = nil
        clearSensitiveState()
        state = .disabled
        lastError = nil
        isSuspended = false
    }

    func retryAfterPermissionChange() {
        scheduleApply(settingsStore.settings.clipboard)
    }

    func scheduleApplyFromCurrentSettings() {
        scheduleApply(settingsStore.settings.clipboard)
    }

    func scheduleApply(_ settings: ClipboardSettings) {
        guard isRunning else { return }
        let generation = lifecycleGeneration
        applyTask?.cancel()
        applyTask = Task { @MainActor [weak self] in
            guard let self,
                  !Task.isCancelled,
                  self.isRunning,
                  generation == self.lifecycleGeneration
            else { return }
            self.apply(settings)
            if generation == self.lifecycleGeneration { self.applyTask = nil }
        }
    }
}
