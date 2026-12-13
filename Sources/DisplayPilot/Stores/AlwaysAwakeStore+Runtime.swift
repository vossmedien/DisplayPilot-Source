import Foundation

@MainActor
extension AlwaysAwakeStore {
    func start(for duration: AlwaysAwakeDuration, closedDisplayMode: Bool) {
        guard hasSessionAccess else { return }
        guard closedLidSnapshot.state != .active && closedLidSnapshot.state != .restoring && !isUpdatingClosedLidSession else { return }
        var next = settingsStore.settings.alwaysAwake
        next.isEnabled = true
        next.defaultDuration = duration
        next.activeUntil = duration.expirationDate(startingAt: dateProvider())
        next.closedDisplayModeEnabled = closedDisplayMode
        apply(next, persists: true, recordsEvent: true)
    }

    func apply(_ next: AlwaysAwakeSettings, persists: Bool, recordsEvent: Bool) {
        lastError = nil
        guard !next.isEnabled || hasSessionAccess else { return }
        if closedLidSnapshot.state == .active || closedLidSnapshot.state == .restoring || isUpdatingClosedLidSession {
            guard !next.isEnabled else {
                lastError = L10n.string("alwaysAwake.power.stopBeforeChanging", "Beende zuerst die aktive Zuklapp-Sitzung.")
                return
            }
            requestClosedLidStop()
        }
        if next.isEnabled && !next.hasEnabledPrevention && !next.closedDisplayModeEnabled {
            lastError = L10n.string(
                "alwaysAwake.error.noPreventionEnabled",
                "Aktiviere mindestens eine Wachhalten-Option."
            )
            DiagnosticsEventStore.shared.recordError(source: "AlwaysAwake", message: lastError)
            return
        }

        do {
            if next.isEnabled {
                try service.enable(settings: next)
            } else {
                service.disable()
            }
            isEnabled = service.isActive
            configuration = next
            remainingSeconds = Self.remainingSeconds(until: next.activeUntil, now: dateProvider())
            scheduleExpirationTimer()
            if persists { settingsStore.setAlwaysAwakeSettings(next) }
            if recordsEvent {
                DiagnosticsEventStore.shared.recordInfo(
                    source: "AlwaysAwake",
                    message: next.isEnabled
                        ? L10n.string("alwaysAwake.enabled", "Wach halten aktiviert.")
                        : L10n.string("alwaysAwake.disabled", "Wach halten deaktiviert.")
                )
            }
        } catch {
            expirationTimer?.invalidate()
            expirationTimer = nil
            isEnabled = service.isActive
            remainingSeconds = nil
            let fallback = Self.configurationAfterFailedApply(
                settingsStore.settings.alwaysAwake,
                isEnabled: isEnabled
            )
            configuration = fallback
            // A failed restore must clear the stale persisted session too.
            // Duration and prevention preferences survive this correction.
            settingsStore.setAlwaysAwakeSettings(fallback)
            lastError = error.localizedDescription
            DiagnosticsEventStore.shared.recordError(source: "AlwaysAwake", message: lastError)
        }
    }

    func handleRuntimeFailure(_ error: Error) {
        operationGeneration &+= 1
        stop(persists: true, recordsEvent: false)
        lastError = error.localizedDescription
        DiagnosticsEventStore.shared.recordError(source: "AlwaysAwake", message: lastError)
    }

    func stop(persists: Bool, recordsEvent: Bool) {
        var next = settingsStore.settings.alwaysAwake
        next.isEnabled = false
        next.activeUntil = nil
        next.closedDisplayModeEnabled = false
        apply(next, persists: persists, recordsEvent: recordsEvent)
    }

    func updateConfiguration(_ update: (inout AlwaysAwakeSettings) -> Void) {
        guard configurationAccessProvider() else { return }
        guard closedLidSnapshot.state != .active && closedLidSnapshot.state != .restoring && !isUpdatingClosedLidSession else { return }
        var next = settingsStore.settings.alwaysAwake
        update(&next)
        guard next.hasEnabledPrevention else {
            lastError = L10n.string(
                "alwaysAwake.error.noPreventionEnabled",
                "Aktiviere mindestens eine Wachhalten-Option."
            )
            DiagnosticsEventStore.shared.recordError(source: "AlwaysAwake", message: lastError)
            return
        }
        next.isEnabled = isEnabled
        if isEnabled {
            apply(next, persists: true, recordsEvent: false)
        } else {
            settingsStore.setAlwaysAwakeSettings(next)
            configuration = next
            lastError = nil
        }
    }

    func scheduleExpirationTimer() {
        expirationTimer?.invalidate()
        expirationTimer = nil
        guard isEnabled, let remainingSeconds else { return }
        let interval = min(15, max(0.25, remainingSeconds))
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshTimeState() }
        }
        RunLoop.main.add(timer, forMode: .common)
        expirationTimer = timer
    }
}
