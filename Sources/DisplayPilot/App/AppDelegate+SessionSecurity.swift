import Foundation
import SessionSecurity

extension AppDelegate {
    var allowsSessionSensitiveActions: Bool {
        sessionSecurityCoordinator?.requireSensitiveAction() == true
    }

    var sessionSecurityActionFailure: DisplayPilotActionResult {
        .failure(L10n.string(
            "sessionSecurity.action.blocked",
            "Diese Aktion bleibt gesperrt, bis die Benutzersitzung wieder sicher aktiv ist."
        ))
    }

    func configureSessionSecurity() {
        guard sessionSecurityCoordinator == nil else { return }
        let coordinator = SessionSecurityCoordinator(
            facts: .current,
            metrics: SessionSecurityMetrics(
                recordSuspension: {
                    LocalHealthMetricsStore.shared.increment(.sessionSuspensions)
                },
                recordResumption: {
                    LocalHealthMetricsStore.shared.increment(.sessionResumptions)
                },
                recordCleanupTimeout: {
                    LocalHealthMetricsStore.shared.increment(.sessionCleanupTimeouts)
                }
            )
        )
        registerSessionSecurityParticipants(with: coordinator)
        coordinator.onDidBecomeReady = { [weak self] reason in
            self?.sessionSecurityDidBecomeReady(reason: reason)
        }
        sessionSecurityCoordinator = coordinator
    }

    func synchronizeSessionSecurityAfterApplicationActivation() {
        guard let coordinator = sessionSecurityCoordinator else { return }
        let currentFacts = SessionSecurityFacts.current
        if coordinator.state == .active, !currentFacts.isUserSessionActive {
            handleSessionSecurityEvent(.sessionDidLock)
            return
        }
        if coordinator.state == .locked, currentFacts.isUserSessionActive {
            handleSessionSecurityEvent(.sessionDidUnlock)
        }
        coordinator.revalidateBlockedParticipants()
    }

    func handleSessionSecurityEvent(_ event: SessionSecurityEvent) {
        guard let coordinator = sessionSecurityCoordinator else { return }
        switch event {
        case .systemWillSleep:
            windowLayoutStore.beginSessionLifecycle()
            container.alwaysAwakeStore.prepareClosedLidForSecurityTransition(isScreenLock: false)
            container.clipboardAutoClearCoordinator.handle(.sleep)
        case .sessionDidLock:
            windowLayoutStore.beginSessionLifecycle()
            container.alwaysAwakeStore.prepareClosedLidForSecurityTransition(isScreenLock: true)
            container.clipboardAutoClearCoordinator.handle(.sessionLock)
        case .applicationWillTerminate:
            container.alwaysAwakeStore.prepareClosedLidForSecurityTransition(isScreenLock: false)
        default:
            break
        }
        if event == .systemDidWake,
           !SessionSecurityFacts.current.isUserSessionActive {
            container.clipboardAutoClearCoordinator.handle(.sessionLock)
            _ = coordinator.handle(.sessionDidLock)
        }
        let previousState = coordinator.state
        let state = coordinator.handle(event)
        guard state != .active else { return }
        displayRefreshCoordinator.cancel()
        if state != previousState {
            DisplayPilotLog.performance.info(
                "Session security transitioned to \(state.rawValue, privacy: .public)"
            )
        }
    }

    /// macOS can briefly deny a granted permission right after unlock or wake.
    /// Without another look the affected feature stayed off until the app was opened.
    func scheduleBlockedParticipantRetry(delays: [Duration] = [.seconds(2), .seconds(8), .seconds(30)]) {
        blockedParticipantRetry?.cancel()
        blockedParticipantRetry = nil
        guard let coordinator = sessionSecurityCoordinator,
              !coordinator.blockedParticipantIdentifiers.isEmpty
        else { return }
        blockedParticipantRetry = Task { [weak coordinator] in
            for delay in delays {
                try? await Task.sleep(for: delay)
                guard !Task.isCancelled, let coordinator else { return }
                await coordinator.resumeUnblockedParticipants()
            }
        }
    }

    func sessionSecurityDidBecomeReady(reason: SessionSecurityActivationReason) {
        guard allowsSessionSensitiveActions else { return }
        container.updateService.resumeAfterSessionSecurity()
        if shouldApplyFeatureRuntimeAfterSessionResume {
            applyFeatureRuntime()
            refreshWindowExceptions()
        } else {
            // Feature changes published while the session gate was closed were
            // deliberately not applied. Replay them after participant resume;
            // active IDs stay intact so unchanged runtimes are not restarted.
            reconcileFeatureRuntime()
            resumeSessionActionSurfaces()
        }
        scheduleBlockedParticipantRetry()
        applyPresentationPrivacy(container.privacyGuardStore.settings)
        store?.refresh()
        let isWake = reason == .wake
        scheduleDisplayDependentRefresh(
            reason: isWake ? "wake" : "unlock",
            delayNanoseconds: isWake ? 800_000_000 : 500_000_000,
            invalidatesCaches: true,
            autoRestoreTrigger: isWake ? .wake : .unlock
        )
        automationEventRouter?.handle(.wakeOrUnlock)
        DisplayPilotLog.performance.info(
            "Session security resumed after permission and capability rechecks"
        )
    }
}
