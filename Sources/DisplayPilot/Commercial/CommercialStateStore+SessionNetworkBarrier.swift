import Foundation

extension CommercialStateStore {
    func beginSessionSecurityNetworkSuspension() {
        guard !isSessionNetworkSuspended else { return }
        // A request that crossed the lock boundary is invalidated below. Keep
        // one refresh queued so unlocking cannot lose the only automatic
        // Managed Full claim/refresh merely because that request is still
        // unwinding on the main actor.
        if isWorking {
            hasPendingSessionNetworkRefresh = true
            if isForcedEntitlementRevalidationInFlight {
                hasPendingForcedEntitlementRevalidation = true
            }
        }
        sessionNetworkGeneration &+= 1
        isSessionNetworkSuspended = true
        eligibleReleaseDownloadTask?.cancel()
        sessionNetworkSuspensionHandler?()
    }

    @discardableResult
    func deferSessionNetworkRefreshIfNeeded() -> Bool {
        guard isSessionNetworkSuspended else { return false }
        hasPendingSessionNetworkRefresh = true
        if isForcedEntitlementRevalidationInFlight {
            hasPendingForcedEntitlementRevalidation = true
        }
        return true
    }

    @discardableResult
    func requireSessionNetworkRequest() -> Bool {
        guard allowsSessionNetworkRequests else {
            lastError = L10n.string(
                "commercial.error.sessionNetworkSuspended",
                "Online-Aktionen bleiben gesperrt, bis die Benutzersitzung wieder sicher aktiv ist."
            )
            return false
        }
        return true
    }

    func resumeSessionSecurityNetworkEvents() {
        guard isSessionNetworkSuspended else { return }
        isSessionNetworkSuspended = false
        if !resumePendingForcedEntitlementRevalidationIfPossible() {
            resumePendingSessionNetworkRefreshIfPossible()
        }
    }

    func finishSessionNetworkOperation() {
        isWorking = false
        if !resumePendingForcedEntitlementRevalidationIfPossible() {
            resumePendingSessionNetworkRefreshIfPossible()
        }
    }

    private func resumePendingSessionNetworkRefreshIfPossible() {
        guard !isSessionNetworkSuspended,
              !isWorking,
              hasPendingSessionNetworkRefresh
        else { return }
        hasPendingSessionNetworkRefresh = false
        // The invalidated pre-lock request may already have consumed the
        // event-refresh throttle. The deferred post-unlock retry is a distinct
        // security generation and must be allowed through immediately.
        lastAutomaticRefreshAttempt = nil
        handleRuntimeEvent(.periodicRefresh)
    }

    func captureSessionNetworkGeneration() -> UInt64? {
        guard allowsSessionNetworkRequests, !Task.isCancelled else { return nil }
        return sessionNetworkGeneration
    }

    func sessionNetworkOperationIsCurrent(_ generation: UInt64) -> Bool {
        allowsSessionNetworkRequests &&
            sessionNetworkGeneration == generation &&
            !Task.isCancelled
    }

    func requireSessionNetworkOperationCurrent(_ generation: UInt64) throws {
        guard sessionNetworkOperationIsCurrent(generation) else {
            throw CancellationError()
        }
    }

    func performV2(
        successMessage: String?,
        operation: (UInt64) async throws -> Void
    ) async {
        guard !isWorking else {
            if isForcedEntitlementRevalidationInFlight {
                hasPendingForcedEntitlementRevalidation = true
            }
            return
        }
        guard !deferSessionNetworkRefreshIfNeeded() else { return }
        guard let generation = captureSessionNetworkGeneration() else { return }
        isWorking = true
        lastError = nil
        if successMessage != nil { statusMessage = nil }
        defer { finishSessionNetworkOperation() }
        do {
            try await operation(generation)
            try requireSessionNetworkOperationCurrent(generation)
            if let successMessage { statusMessage = successMessage }
        } catch is CancellationError {
            return
        } catch CommercialV2APIError.deviceLimit(let activeDevices) {
            guard sessionNetworkOperationIsCurrent(generation) else { return }
            devices = activeDevices
            lastError = CommercialV2APIError.deviceLimit(devices: activeDevices).localizedDescription
        } catch CommercialV2APIError.signedDeny(let receipt, let code) {
            guard sessionNetworkOperationIsCurrent(generation) else { return }
            do {
                try persistAndApplyV2(receipt, permitsClockRecovery: true)
                try resolveCommercialAccessRevalidationQuarantine()
                lastError = CommercialV2APIError.signedDeny(
                    receipt: receipt,
                    code: code
                ).localizedDescription
            } catch {
                lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            }
        } catch {
            guard sessionNetworkOperationIsCurrent(generation) else { return }
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }
}
