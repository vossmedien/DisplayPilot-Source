import Foundation

extension CommercialStateStore {
    func bootstrap() async {
        guard configuration.enforcesCommerce, configuration.isOperational else { return }
        if usesV2Runtime {
            reEvaluateCachedV2Receipt()
            if isCommercialAccessRevalidationQuarantined {
                if configuration.managedFullAccessBootstrap {
                    lastAutomaticRefreshAttempt = Date()
                }
                await revalidateCommercialAccessAfterDeviceSyncRevocation()
                if isCommercialAccessRevalidationQuarantined
                    || configuration.managedFullAccessBootstrap {
                    runtimeScheduler.start()
                }
                return
            }
            guard configuration.managedFullAccessBootstrap else { return }
            if deferSessionNetworkRefreshIfNeeded() {
                runtimeScheduler.start()
                return
            }
            if v2ReceiptSummary?.accessMode == .managedFull {
                lastAutomaticRefreshAttempt = Date()
                await refreshV2Receipt(announcesSuccess: false)
            } else {
                switch v2AccessState {
                case .noReceipt, .trialExpired, .trialDenied:
                    await claimManagedFullAccessV2()
                    if isManagedFullAccessActive { lastAutomaticRefreshAttempt = Date() }
                case .trialActive, .perpetualActive, .perpetualDenied:
                    break
                }
            }
            // Start NWPath monitoring after the first request. Its initial
            // satisfied event can then retry a failed claim instead of being
            // discarded while `isWorking` is true and waiting six hours.
            runtimeScheduler.start()
            return
        }
        runtimeScheduler.start()
        reEvaluateCachedEntitlement()
        scheduleCurrentDeadline()
        guard (try? secureStore.string(for: .commercialEntitlementToken)) != nil else { return }
        guard !deferSessionNetworkRefreshIfNeeded() else { return }
        await refreshEntitlement(announcesSuccess: false)
    }

    func refreshEntitlement(announcesSuccess: Bool) async {
        if usesV2Runtime {
            reEvaluateCachedV2Receipt()
            if configuration.managedFullAccessBootstrap,
               v2ReceiptSummary?.accessMode != .managedFull {
                switch v2AccessState {
                case .noReceipt, .trialExpired, .trialDenied:
                    await claimManagedFullAccessV2()
                    return
                case .trialActive, .perpetualActive, .perpetualDenied:
                    break
                }
            }
            await refreshV2Receipt(announcesSuccess: announcesSuccess)
            return
        }
        let success = announcesSuccess
            ? L10n.string("commercial.message.statusCurrent", "Der Lizenzstatus ist aktuell.")
            : nil
        await perform(successMessage: success) { generation in
            guard let token = try secureStore.string(for: .commercialEntitlementToken) else { return }
            let entitlement = try await api.refresh(token: token, installationID: installationID)
            try requireSessionNetworkOperationCurrent(generation)
            try persistAndApply(entitlement, permitsClockRecovery: true)
            try resolveCommercialAccessRevalidationQuarantine()
            if let licenseKey = try secureStore.string(for: .commercialLicenseKey) {
                try requireSessionNetworkOperationCurrent(generation)
                let refreshedDevices = try await api.listDevices(licenseKey: licenseKey).devices
                try requireSessionNetworkOperationCurrent(generation)
                devices = refreshedDevices
            }
        }
    }

    func perform(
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
        } catch CommercialAPIError.deviceLimit(let entitlement, let activeDevices) {
            guard sessionNetworkOperationIsCurrent(generation) else { return }
            devices = activeDevices
            applySignedDeny(
                entitlement,
                fallbackError: CommercialAPIError.deviceLimit(
                    entitlement: entitlement,
                    devices: activeDevices
                ),
                generation: generation
            )
        } catch CommercialAPIError.definitiveDeny(let entitlement, let code) {
            guard sessionNetworkOperationIsCurrent(generation) else { return }
            applySignedDeny(
                entitlement,
                fallbackError: CommercialAPIError.definitiveDeny(entitlement: entitlement, code: code),
                generation: generation
            )
        } catch {
            guard sessionNetworkOperationIsCurrent(generation) else { return }
            lastError = error.localizedDescription
        }
    }

    private func applySignedDeny(
        _ entitlement: SignedCommercialEntitlement,
        fallbackError: Error,
        generation: UInt64
    ) {
        guard sessionNetworkOperationIsCurrent(generation) else { return }
        do {
            try persistAndApply(entitlement, permitsClockRecovery: true)
            try resolveCommercialAccessRevalidationQuarantine()
            lastError = fallbackError.localizedDescription
        } catch {
            lastError = error.localizedDescription
        }
    }
}
