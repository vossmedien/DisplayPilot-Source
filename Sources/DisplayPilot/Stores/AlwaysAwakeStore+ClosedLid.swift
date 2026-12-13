import DisplayPilotPowerIPC
import Foundation

@MainActor
extension AlwaysAwakeStore {
    func refreshPowerHelperAvailability() async {
        powerHelperAvailability = await powerHelperRegistration.availability()
        guard powerHelperAvailability == .enabled, !isUpdatingClosedLidSession else { return }
        do {
            let status = try await powerHelperClient.send(.init(command: .status))
            if !isUpdatingClosedLidSession { publishClosedLidSnapshot(status) }
        } catch { lastError = Self.closedLidError(error) }
    }

    func installPowerHelper() async {
        guard hasSessionAccess else { return }
        lastError = nil
        do { powerHelperAvailability = try await powerHelperRegistration.register() }
        catch { lastError = Self.closedLidError(error) }
        await refreshPowerHelperAvailability()
    }

    func removePowerHelper() async {
        guard hasSessionAccess, !isUpdatingClosedLidSession else { return }
        operationGeneration &+= 1
        closedLidHeartbeatTask?.cancel()
        isUpdatingClosedLidSession = true
        defer { isUpdatingClosedLidSession = false }
        do {
            powerHelperAvailability = try await powerHelperRegistration.unregister(afterStopping: powerHelperClient)
            publishClosedLidSnapshot(.init(state: .idle))
        } catch {
            lastError = Self.closedLidError(error)
            startClosedLidHeartbeat()
        }
    }

    func startClosedLidSession(options: PowerSessionOptions) async {
        guard hasSessionAccess, options.isValid, !isUpdatingClosedLidSession,
              closedLidSnapshot.state != .active && closedLidSnapshot.state != .restoring else { return }
        operationGeneration &+= 1
        let generation = operationGeneration
        isUpdatingClosedLidSession = true
        defer { if generation == operationGeneration { isUpdatingClosedLidSession = false } }
        lastError = nil
        let sessionID = UUID()
        do {
            powerHelperAvailability = await powerHelperRegistration.availability()
            guard !Task.isCancelled, generation == operationGeneration, hasSessionAccess else { return }
            guard powerHelperAvailability == .enabled else { throw PowerHelperFailure.helperUnavailable }
            let result = try await powerHelperClient.send(.init(command: .begin, sessionID: sessionID, options: options))
            guard !Task.isCancelled, generation == operationGeneration, hasSessionAccess else {
                _ = try? await powerHelperClient.send(.init(command: .end, sessionID: sessionID))
                return
            }
            guard result.state == .active, result.sessionID == sessionID, result.failure == nil else {
                if result.state == .restoring {
                    publishClosedLidSnapshot(result)
                    startClosedLidHeartbeat()
                }
                throw result.failure ?? PowerHelperFailure.helperUnavailable
            }
            service.disable()
            expirationTimer?.invalidate()
            expirationTimer = nil
            publishClosedLidSnapshot(result)
            startClosedLidHeartbeat()
        } catch {
            if generation == operationGeneration { lastError = Self.closedLidError(error) }
        }
    }

    func extendClosedLidSession(by seconds: TimeInterval) async {
        guard hasSessionAccess, !isUpdatingClosedLidSession, let sessionID = closedLidSnapshot.sessionID else { return }
        let generation = operationGeneration
        do {
            let result = try await powerHelperClient.send(.init(command: .renew, sessionID: sessionID, extensionSeconds: seconds))
            guard generation == operationGeneration else { return }
            publishClosedLidSnapshot(result)
        } catch {
            guard generation == operationGeneration else { return }
            lastError = Self.closedLidError(error)
            requestClosedLidStop()
        }
    }

    func requestClosedLidStop() {
        operationGeneration &+= 1
        let generation = operationGeneration
        closedLidHeartbeatTask?.cancel()
        closedLidHeartbeatTask = nil
        let sessionID = closedLidSnapshot.sessionID
        let wasStarting = isUpdatingClosedLidSession
        isUpdatingClosedLidSession = false
        guard sessionID != nil || closedLidSnapshot.state == .restoring || wasStarting else { return }
        closedLidSnapshot.state = .restoring
        Task { [weak self, powerHelperClient] in
            if wasStarting && sessionID == nil {
                await powerHelperClient.disconnect()
            }
            do {
                let result = try await powerHelperClient.send(.init(command: .end, sessionID: sessionID))
                guard let self, generation == operationGeneration else { return }
                publishClosedLidSnapshot(result)
                if result.state == .restoring { startClosedLidHeartbeat() }
            } catch {
                guard let self, generation == operationGeneration else { return }
                lastError = Self.closedLidError(error)
                startClosedLidHeartbeat()
            }
        }
    }

    /// AppDelegate supplies the event before the general suspension barrier. All other events retain stop semantics.
    func prepareClosedLidForSecurityTransition(isScreenLock: Bool) {
        allowsClosedLidContinuationAtLock = isScreenLock && closedLidSnapshot.state == .active
        if !isScreenLock { requestClosedLidStop() }
    }

    func publishClosedLidSnapshot(_ snapshot: PowerHelperSnapshot) {
        closedLidSnapshot = snapshot
        if snapshot.state == .active || configuration.closedDisplayModeEnabled {
            var next = settingsStore.settings.alwaysAwake
            next.isEnabled = snapshot.state == .active
            next.closedDisplayModeEnabled = snapshot.state == .active
            next.activeUntil = snapshot.state == .active ? snapshot.endsAt : nil
            configuration = next
            if settingsStore.settings.alwaysAwake != next { settingsStore.setAlwaysAwakeSettings(next) }
            isEnabled = snapshot.state == .active || service.isActive
            remainingSeconds = snapshot.endsAt.map { max(0, $0.timeIntervalSince(dateProvider())) }
        }
        if let failure = snapshot.failure { lastError = Self.closedLidError(failure) }
    }

    func startClosedLidHeartbeat() {
        closedLidHeartbeatTask?.cancel()
        closedLidHeartbeatTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(PowerHelperLimits.heartbeatSeconds)) }
                catch { return }
                guard let self else { return }
                let generation = operationGeneration
                let command: PowerHelperCommand = closedLidSnapshot.state == .active ? .renew : .status
                do {
                    let result = try await powerHelperClient.send(.init(command: command, sessionID: closedLidSnapshot.sessionID))
                    guard !Task.isCancelled, generation == operationGeneration else { return }
                    publishClosedLidSnapshot(result)
                    if result.state == .idle || result.state == .unavailable { return }
                } catch {
                    guard !Task.isCancelled, generation == operationGeneration else { return }
                    closedLidSnapshot.state = .restoring
                    lastError = Self.closedLidError(error)
                    // No successful heartbeat means the daemon's independent 60-second lease expires.
                }
            }
        }
    }
}
