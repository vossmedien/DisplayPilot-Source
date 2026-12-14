import AppKit
import Combine
import Foundation
import OSLog

@MainActor
final class WindowSwitcherCoordinator {
    private static let logger = Logger(subsystem: "de.vossmedien.DisplayPilot", category: "WindowSwitcherCoordinator")

    let store: WindowSwitcherStore

    private let settingsStore: DisplayPilotSettingsStore
    private let workspaceNotificationCenter: NotificationCenter
    private let panelController: WindowSwitcherPanelController
    private let keyboardService: WindowSwitcherKeyboardManaging
    let altTabManager: AltTabManaging
    private let runtimeAccessProvider: @MainActor () -> Bool
    private let onSelectionFocused: ((WindowSwitcherItem) -> Void)?
    var pausesAppShortcuts = false {
        didSet {
            guard oldValue != pausesAppShortcuts, !cancellables.isEmpty else { return }
            apply(settingsStore.settings.windowSwitcher)
        }
    }
    private var cancellables: Set<AnyCancellable> = []
    private var warmUpTask: Task<Void, Never>?
    var windowActivityObservationTasks: [Task<Void, Never>] = []
    var didTerminateAltTabForCurrentLaunch = false
    private var isSessionSecuritySuspended = false

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        store: WindowSwitcherStore = .shared,
        altTabManager: AltTabManaging = AltTabPreferenceImporter(),
        keyboardService: WindowSwitcherKeyboardManaging? = nil,
        secureInputChecker: any WindowSwitcherSecureInputChecking = SystemWindowSwitcherSecureInputChecker(),
        workspaceNotificationCenter: NotificationCenter = NSWorkspace.shared.notificationCenter,
        runtimeAccessProvider: @escaping @MainActor () -> Bool = { true },
        onSelectionFocused: ((WindowSwitcherItem) -> Void)? = nil
    ) {
        self.settingsStore = settingsStore
        self.workspaceNotificationCenter = workspaceNotificationCenter
        self.store = store
        self.altTabManager = altTabManager
        self.runtimeAccessProvider = runtimeAccessProvider
        self.onSelectionFocused = onSelectionFocused
        self.panelController = WindowSwitcherPanelController(store: store)
        let liveKeyboardService = WindowSwitcherKeyboardService(
            onBegin: { shortcut, reverse in store.begin(shortcut: shortcut, reverse: reverse) },
            onAdvance: { reverse in store.advance(reverse: reverse) },
            onCommit: { store.commitSelection() },
            onCancel: { store.cancel() },
            onAction: { action in store.perform(action) },
            onSearchCharacter: { character in store.updateSearch(with: character) },
            onDeleteSearchCharacter: { store.deleteBackwardSearchCharacter() },
            secureInputChecker: secureInputChecker
        )
        self.keyboardService = keyboardService ?? liveKeyboardService
    }

    func start() {
        cancellables.removeAll()
        store.onSelectedItemFocused = { [weak self] item in
            self?.onSelectionFocused?(item)
        }
        store.onRequestKeyboardHealthRefresh = { [weak self] in
            self?.keyboardService.refreshHealth() ?? WindowSwitcherKeyboardHealth()
        }
        apply(settingsStore.settings.windowSwitcher)

        settingsStore.$settings
            .map(\.windowSwitcher)
            .removeDuplicates()
            .dropFirst()
            .sink { [weak self] settings in
                self?.apply(settings)
            }
            .store(in: &cancellables)

        store.$isPresented
            .removeDuplicates()
            .sink { [weak self] isPresented in
                self?.keyboardService.setOverlayPresented(isPresented)
            }
            .store(in: &cancellables)
    }

    func stop() {
        stopRuntimeResources()
        store.cancel()
        store.onSelectedItemFocused = nil
        store.onRequestKeyboardHealthRefresh = nil
        cancellables.removeAll()
    }

    func suspendForSessionSecurity() {
        isSessionSecuritySuspended = true
        stopRuntimeResources()
        store.suspendForSessionSecurity()
    }

    func purgeForSessionSecurity() {
        store.purgeForSessionSecurity()
    }

    func canResumeAfterSessionSecurity() -> Bool {
        let settings = settingsStore.settings.windowSwitcher
        guard settings.isEnabled, runtimeAccessProvider() else { return true }
        return store.permissionChecker.isInputMonitoringTrusted(prompt: false)
    }

    func resumeAfterSessionSecurity() {
        let settings = settingsStore.settings.windowSwitcher
        guard canResumeAfterSessionSecurity() else {
            stopRuntimeResources()
            return
        }
        isSessionSecuritySuspended = false
        store.endSessionSecuritySuspension()
        guard canRun(settings) else {
            stopRuntimeResources()
            store.cancel()
            return
        }
        apply(settings)
        store.resumeAfterSessionSecurity()
    }

    private func apply(_ settings: WindowSwitcherSettings) {
        guard canRun(settings) else {
            stopRuntimeResources()
            if !isSessionSecuritySuspended {
                store.cancel()
            }
            return
        }
        store.startRuntimeLifecycle()
        reconcileWindowActivityObservation(for: settings)
        do {
            let health = try keyboardService.update(settings: settings)
            store.updateKeyboardHealth(health)
            schedulePanelWarmUp(settings: settings)
            maybeTerminateAltTab(settings: settings, keyboardHealth: health)
        } catch {
            store.updateKeyboardHealth(keyboardService.refreshHealth())
            warmUpTask?.cancel()
            warmUpTask = nil
            let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DiagnosticsEventStore.shared.recordError(source: "WindowSwitcher", message: redactedError)
            Self.logger.error("Window switcher keyboard update failed: \(redactedError, privacy: .public)")
        }
    }

    private func reconcileWindowActivityObservation(for settings: WindowSwitcherSettings) {
        guard canRun(settings) else {
            cancelWindowActivityObservation()
            return
        }
        guard windowActivityObservationTasks.isEmpty else { return }
        observeWindowActivityForWarmUp()
    }

    private func schedulePanelWarmUp(
        settings: WindowSwitcherSettings,
        delayNanoseconds: UInt64 = 300_000_000
    ) {
        warmUpTask?.cancel()
        guard canRun(settings) else {
            warmUpTask = nil
            return
        }

        warmUpTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: delayNanoseconds)
            guard !Task.isCancelled else {
                return
            }

            await MainActor.run {
                guard let self,
                      self.canRun(self.settingsStore.settings.windowSwitcher)
                else { return }
                self.panelController.warmUp()
            }
        }
    }

    private func observeWindowActivityForWarmUp() {
        cancelWindowActivityObservation()
        let structuralNames: [Notification.Name] = [
            NSWorkspace.didLaunchApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification
        ]

        windowActivityObservationTasks = structuralNames.map { [workspaceNotificationCenter] name in
            Task { @MainActor [weak self] in
                for await _ in workspaceNotificationCenter.notifications(named: name) {
                    guard let self, !Task.isCancelled else { return }
                    self.schedulePanelWarmUp(
                        settings: self.settingsStore.settings.windowSwitcher,
                        delayNanoseconds: 450_000_000
                    )
                }
            }
        }

        windowActivityObservationTasks.append(Task { @MainActor [weak self, workspaceNotificationCenter] in
            for await _ in workspaceNotificationCenter.notifications(
                named: NSWorkspace.didActivateApplicationNotification
            ) {
                guard let self, !Task.isCancelled else { return }
                self.schedulePanelWarmUp(
                    settings: self.settingsStore.settings.windowSwitcher,
                    delayNanoseconds: 2_500_000_000
                )
            }
        })
    }

    private func cancelWindowActivityObservation() {
        windowActivityObservationTasks.forEach { $0.cancel() }
        windowActivityObservationTasks.removeAll()
    }

    private func canRun(_ settings: WindowSwitcherSettings) -> Bool {
        !pausesAppShortcuts && !isSessionSecuritySuspended && settings.isEnabled && runtimeAccessProvider()
    }

    private func stopRuntimeResources() {
        warmUpTask?.cancel()
        warmUpTask = nil
        cancelWindowActivityObservation()
        keyboardService.stop()
        store.updateKeyboardHealth(keyboardService.refreshHealth())
        store.stopRuntimeLifecycle()
    }

}
