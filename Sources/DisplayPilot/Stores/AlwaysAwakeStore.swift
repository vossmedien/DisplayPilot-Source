import Combine
import DisplayPilotPowerIPC
import Foundation

@MainActor
final class AlwaysAwakeStore: ObservableObject {
    static let shared = AlwaysAwakeStore()

    @Published var isEnabled: Bool
    @Published var configuration: AlwaysAwakeSettings
    @Published var remainingSeconds: TimeInterval?
    @Published private(set) var closedDisplayReadiness: ClosedDisplayReadiness?
    @Published private(set) var isCheckingClosedDisplayReadiness = false
    @Published var lastError: String?
    @Published var closedLidSnapshot = PowerHelperSnapshot(state: .idle)
    @Published var powerHelperAvailability: PowerHelperAvailability = .notPackaged
    @Published var isUpdatingClosedLidSession = false

    let settingsStore: DisplayPilotSettingsStore
    let service: AlwaysAwakeManaging
    private let readinessChecker: ClosedDisplayReadinessChecking
    let dateProvider: () -> Date
    let sessionAccessProvider: @MainActor () -> Bool
    let configurationAccessProvider: @MainActor () -> Bool
    var expirationTimer: Timer?
    var operationGeneration: UInt64 = 0
    let powerHelperClient: any PowerHelperMessaging
    let powerHelperRegistration: any PowerHelperRegistering
    var closedLidHeartbeatTask: Task<Void, Never>?
    var allowsClosedLidContinuationAtLock = false
    private(set) var isSessionSecuritySuspended = false

    var hasSessionAccess: Bool {
        !isSessionSecuritySuspended && sessionAccessProvider()
    }

    init(
        settingsStore: DisplayPilotSettingsStore = .shared,
        service: AlwaysAwakeManaging = AlwaysAwakeService(),
        powerHelperClient: any PowerHelperMessaging = PowerHelperClient(),
        powerHelperRegistration: any PowerHelperRegistering = PowerHelperRegistration(),
        readinessChecker: ClosedDisplayReadinessChecking = ClosedDisplayReadinessService(),
        dateProvider: @escaping () -> Date = Date.init,
        sessionAccessProvider: @escaping @MainActor () -> Bool = { true },
        configurationAccessProvider: @escaping @MainActor () -> Bool = { true }
    ) {
        let initialConfiguration = settingsStore.settings.alwaysAwake
        self.settingsStore = settingsStore
        self.service = service
        self.powerHelperClient = powerHelperClient
        self.powerHelperRegistration = powerHelperRegistration
        self.readinessChecker = readinessChecker
        self.dateProvider = dateProvider
        self.sessionAccessProvider = sessionAccessProvider
        self.configurationAccessProvider = configurationAccessProvider
        self.configuration = initialConfiguration
        self.isEnabled = service.isActive
        self.remainingSeconds = service.isActive ? Self.remainingSeconds(
            until: initialConfiguration.activeUntil,
            now: dateProvider()
        ) : nil
        service.runtimeFailureHandler = { [weak self] error in
            self?.handleRuntimeFailure(error)
        }
    }

    func restoreConfiguredState() {
        let restored = settingsStore.settings.alwaysAwake
        configuration = restored

        // A stored preference is not authorization for a fresh privileged background session.
        if restored.closedDisplayModeEnabled {
            if closedLidSnapshot.state != .active { stop(persists: true, recordsEvent: false) }
            return
        }

        guard !restored.isEnabled || hasSessionAccess else {
            suspendForTermination()
            return
        }

        if restored.isEnabled,
           let activeUntil = restored.activeUntil,
           activeUntil <= dateProvider() {
            stop(persists: true, recordsEvent: false)
            return
        }

        apply(restored, persists: false, recordsEvent: false)
    }

    func setEnabled(_ enabled: Bool) {
        if enabled {
            guard hasSessionAccess else { return }
            start(for: configuration.defaultDuration, closedDisplayMode: false)
        } else {
            stop(persists: true, recordsEvent: true)
        }
    }

    func start(for duration: AlwaysAwakeDuration) {
        guard hasSessionAccess else { return }
        if closedLidSnapshot.state == .active {
            Task { await extendClosedLidSession(by: duration.timeInterval ?? 86_400) }
        } else { start(for: duration, closedDisplayMode: false) }
    }

    func startClosedDisplayMode(for duration: AlwaysAwakeDuration) async {
        await startClosedLidSession(options: .init(
            durationSeconds: duration.timeInterval, allowsBattery: false, enablesLowPowerMode: false
        ))
    }

    func stopClosedDisplayMode() { stop(persists: true, recordsEvent: true) }

    @discardableResult
    func refreshClosedDisplayReadiness() async -> ClosedDisplayReadiness {
        isCheckingClosedDisplayReadiness = true
        let readiness = await readinessChecker.currentReadiness()
        closedDisplayReadiness = readiness
        isCheckingClosedDisplayReadiness = false
        return readiness
    }

    func setDefaultDuration(_ duration: AlwaysAwakeDuration) {
        guard configurationAccessProvider() else { return }
        var next = settingsStore.settings.alwaysAwake
        next.defaultDuration = duration
        settingsStore.setAlwaysAwakeSettings(next)
        configuration = next
    }

    func setPreventsDisplaySleep(_ enabled: Bool) { updateConfiguration { $0.preventsDisplaySleep = enabled } }

    func setPreventsSystemSleep(_ enabled: Bool) { updateConfiguration { $0.preventsSystemSleep = enabled } }

    func setPreventsScreenSaver(_ enabled: Bool) { updateConfiguration { $0.preventsScreenSaver = enabled } }

    func suspendForTermination() {
        requestClosedLidStop()
        operationGeneration &+= 1
        expirationTimer?.invalidate()
        expirationTimer = nil
        service.disable()
        isEnabled = false
        remainingSeconds = nil
        isCheckingClosedDisplayReadiness = false
        lastError = nil
    }

    /// An explicit toolbox deactivation ends the current session and clears its
    /// persisted deadline. It must also invalidate an in-flight readiness check.
    func stopForFeatureDeactivation() {
        operationGeneration &+= 1
        endPersistedSession()
    }

    /// Only a previously authorized helper session may survive the explicit screen-lock event.
    /// The caller's action gate remains closed and normal IOKit assertions are always released.
    func beginSessionSecuritySuspension() {
        guard !isSessionSecuritySuspended else { return }
        isSessionSecuritySuspended = true
        operationGeneration &+= 1
        isCheckingClosedDisplayReadiness = false
        if allowsClosedLidContinuationAtLock, closedLidSnapshot.state == .active {
            allowsClosedLidContinuationAtLock = false
            service.disable()
            startClosedLidHeartbeat()
            return
        }
        allowsClosedLidContinuationAtLock = false
        endPersistedSession()
    }

    /// Unlock only re-opens the action gate. It never restores the ended session.
    func resumeAfterSessionSecurity() {
        isSessionSecuritySuspended = false
        configuration = settingsStore.settings.alwaysAwake
    }

    private func endPersistedSession() {
        let persisted = settingsStore.settings.alwaysAwake
        guard persisted.isEnabled || persisted.activeUntil != nil ||
                persisted.closedDisplayModeEnabled || isEnabled || service.isActive || isUpdatingClosedLidSession ||
                closedLidSnapshot.state == .active || closedLidSnapshot.state == .restoring
        else {
            configuration = persisted
            return
        }
        stop(persists: true, recordsEvent: false)
    }

    func reloadFromSettings() {
        configuration = settingsStore.settings.alwaysAwake
        restoreConfiguredState()
    }

    func refreshTimeState(now: Date? = nil) {
        if closedLidSnapshot.state == .active {
            remainingSeconds = closedLidSnapshot.endsAt.map { max(0, $0.timeIntervalSince(now ?? dateProvider())) }
            return
        }
        guard isEnabled, let activeUntil = configuration.activeUntil else {
            remainingSeconds = nil
            return
        }

        let remaining = activeUntil.timeIntervalSince(now ?? dateProvider())
        guard remaining > 0 else {
            stop(persists: true, recordsEvent: false)
            DiagnosticsEventStore.shared.recordInfo(
                source: "AlwaysAwake",
                message: L10n.string("alwaysAwake.expired", "Wachhalten ist planmäßig beendet.")
            )
            return
        }
        remainingSeconds = remaining
    }

}
