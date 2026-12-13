import AppKit
import Combine
import Foundation

@MainActor
final class ClipboardSequentialPasteCoordinator: ObservableObject {
    @Published private(set) var state: ClipboardSequentialPasteRuntimeState = .stopped

    var isPerformingPaste: Bool { requestQueue.isProcessing }
    let settingsStore: DisplayPilotSettingsStore
    let repositoryProvider: ClipboardRepositoryProvider
    let pasteService: any ClipboardPasting
    private let permissionChecker: any PermissionChecking
    let secureInputChecker: any WindowSwitcherSecureInputChecking
    let poster: any ClipboardSequentialPastePosting
    private let allowsKeyboardInterception: Bool
    let activeBundleIdentifier: @MainActor @Sendable () -> String?
    let requestQueue = ClipboardSequentialPasteRequestQueue()
    private var keyboardService: ClipboardSequentialPasteKeyboardService?
    var currentStack: ClipboardStack?
    var isRunning = false
    var isSessionSecuritySuspended = false
    private var reloadTask: Task<Void, Never>?
    private var cancellables: Set<AnyCancellable> = []

    init(
        settingsStore: DisplayPilotSettingsStore,
        repositoryProvider: ClipboardRepositoryProvider,
        pasteService: any ClipboardPasting,
        permissionChecker: any PermissionChecking = SystemPermissionChecker(),
        secureInputChecker: any WindowSwitcherSecureInputChecking =
            SystemWindowSwitcherSecureInputChecker(),
        poster: any ClipboardSequentialPastePosting = NativeClipboardSequentialPastePoster(),
        activeBundleIdentifier: @escaping @MainActor @Sendable () -> String? = {
            NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        },
        allowsKeyboardInterception: Bool = true
    ) {
        self.settingsStore = settingsStore
        self.repositoryProvider = repositoryProvider
        self.pasteService = pasteService
        self.permissionChecker = permissionChecker
        self.secureInputChecker = secureInputChecker
        self.poster = poster
        self.activeBundleIdentifier = activeBundleIdentifier
        self.allowsKeyboardInterception = allowsKeyboardInterception
    }

    func start() {
        guard !isRunning else {
            refreshStack()
            return
        }
        isRunning = true
        NotificationCenter.default.publisher(for: .displayPilotClipboardStackDidChange)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in self?.refreshStack() }
            }
            .store(in: &cancellables)
        NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didActivateApplicationNotification)
            .receive(on: DispatchQueue.main)
            .sink { @Sendable [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.requestQueue.cancelAll()
                    self?.refreshRuntimeHealth()
                }
            }
            .store(in: &cancellables)
        settingsStore.$settings
            .map(\.clipboard)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] _ in
                self?.requestQueue.cancelAll()
                self?.refreshStack()
            }
            .store(in: &cancellables)
        refreshStack()
    }

    func stop() {
        isRunning = false
        requestQueue.cancelAll()
        reloadTask?.cancel()
        reloadTask = nil
        cancellables.removeAll()
        keyboardService?.stop()
        keyboardService = nil
        currentStack = nil
        state = .stopped
    }

    @discardableResult
    func activate(_ stack: ClipboardStack) -> Bool {
        guard isRunning, !isSessionSecuritySuspended else { return false }
        requestQueue.cancelAll()
        currentStack = stack
        return configureKeyboardForCurrentStack()
    }

    func beginSessionSecuritySuspension() {
        isSessionSecuritySuspended = true
        requestQueue.cancelAll()
        reloadTask?.cancel()
        reloadTask = nil
        keyboardService?.stop()
        keyboardService = nil
        state = .stopped
    }

    func purgeForSessionSecurity() async {
        requestQueue.cancelAll()
        currentStack = nil
    }

    func resumeAfterSessionSecurity(allowingRuntime: Bool = true) async {
        guard isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = false
        if allowingRuntime { refreshStack() }
    }

    private func refreshStack() {
        guard isRunning, !isSessionSecuritySuspended else { return }
        reloadTask?.cancel()
        reloadTask = Task { [weak self] in
            guard let self else { return }
            do {
                let repository = try self.repositoryProvider.repository()
                try await repository.prepare()
                let stack = try await repository.activeStack()
                guard !Task.isCancelled else { return }
                self.currentStack = stack
                _ = self.configureKeyboardForCurrentStack()
            } catch is CancellationError {
                return
            } catch {
                self.keyboardService?.stop()
                self.keyboardService = nil
                self.currentStack = nil
                self.state = .failed
                DisplayPilotLog.clipboard.error(
                    "Sequential paste stack refresh failed without content disclosure"
                )
            }
        }
    }

    func refreshRuntimeHealth() {
        guard currentStack != nil else { return }
        _ = configureKeyboardForCurrentStack()
    }

    @discardableResult
    func configureKeyboardForCurrentStack() -> Bool {
        guard isRunning, !isSessionSecuritySuspended,
              settingsStore.settings.clipboard.canAccessHistory,
              let stack = currentStack, stack.isActive
        else {
            keyboardService?.stop()
            keyboardService = nil
            state = isRunning ? .inactive : .stopped
            return false
        }
        guard allowsKeyboardInterception else {
            keyboardService?.stop()
            keyboardService = nil
            state = .inactive
            return false
        }
        guard permissionChecker.isAccessibilityTrusted(prompt: false),
              permissionChecker.isInputMonitoringTrusted(prompt: false)
        else {
            keyboardService?.stop()
            keyboardService = nil
            state = .missingPermissions
            return false
        }
        if keyboardService == nil {
            let service = ClipboardSequentialPasteKeyboardService(
                permissionChecker: permissionChecker
            ) { [weak self] in
                self?.enqueuePasteRequest()
            }
            do {
                try service.start()
                keyboardService = service
            } catch ClipboardSequentialPasteError.permissionsRequired {
                state = .missingPermissions
                return false
            } catch {
                state = .failed
                DisplayPilotLog.clipboard.error(
                    "Sequential paste listener start failed without content disclosure"
                )
                return false
            }
        }
        state = secureInputChecker.isSecureInputEnabled()
            ? .blockedBySecureInput(remainingCount: stack.remainingCount)
            : .ready(remainingCount: stack.remainingCount)
        return true
    }

    func enqueuePasteRequest() {
        guard isRunning, !isSessionSecuritySuspended else { return }
        requestQueue.enqueue { [weak self] token in
            await self?.processNextPasteRequest(token: token)
        }
    }

    func allowsRuntime(_ token: ClipboardSequentialPasteRequestQueue.Token) -> Bool {
        requestQueue.allows(token) && isRunning && !isSessionSecuritySuspended
            && settingsStore.settings.clipboard.canAccessHistory
    }

    func allowsDestination() -> Bool {
        guard let bundleIdentifier = activeBundleIdentifier() else { return false }
        return bundleIdentifier != FinderCutPasteFocusPolicy.finderBundleIdentifier
            && !settingsStore.settings.clipboard.isApplicationExcluded(bundleIdentifier)
            && !secureInputChecker.isSecureInputEnabled()
    }

    func allowsContinuation(_ token: ClipboardSequentialPasteRequestQueue.Token) -> Bool {
        allowsRuntime(token) && allowsDestination()
    }
    func markFailed() { state = .failed }

    func postPassthrough() {
        do {
            try poster.postPaste()
        } catch {
            state = .failed
            DisplayPilotLog.clipboard.error(
                "Sequential paste could not replay the original paste shortcut"
            )
        }
    }
}
