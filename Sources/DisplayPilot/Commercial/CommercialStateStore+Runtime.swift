import Foundation

extension CommercialStateStore {
    func handleRuntimeEvent(_ event: CommercialRuntimeEvent) {
        guard configuration.enforcesCommerce, configuration.isOperational else { return }
        if usesV2Runtime {
            reEvaluateCachedV2Receipt()
            if isCommercialAccessRevalidationQuarantined {
                guard !isForcedEntitlementRevalidationInFlight,
                      !isForcedEntitlementRevalidationScheduled,
                      !hasPendingForcedEntitlementRevalidation
                else { return }
                Task { [weak self] in
                    await self?.revalidateCommercialAccessAfterDeviceSyncRevocation()
                }
                return
            }
            guard configuration.managedFullAccessBootstrap, !isWorking else { return }
            let operation: @MainActor () async -> Void
            if v2ReceiptSummary?.accessMode == .managedFull,
               (try? secureStore.string(for: .commercialProductReceiptV2)) != nil {
                operation = { [weak self] in
                    await self?.refreshV2Receipt(announcesSuccess: false)
                }
            } else {
                switch v2AccessState {
                case .noReceipt, .trialExpired, .trialDenied:
                    operation = { [weak self] in
                        await self?.claimManagedFullAccessV2()
                    }
                case .trialActive, .perpetualActive, .perpetualDenied:
                    return
                }
            }
            guard !isSessionNetworkSuspended else {
                hasPendingSessionNetworkRefresh = true
                return
            }
            let now = Date()
            guard CommercialSchedulePolicy.allowsAutomaticRefresh(
                now: now,
                lastAttempt: lastAutomaticRefreshAttempt,
                minimumInterval: ProductPolicy.current.minimumEventRefreshInterval
            ) else { return }
            lastAutomaticRefreshAttempt = now
            Task { await operation() }
            return
        }
        reEvaluateCachedEntitlement()
        scheduleCurrentDeadline()
        guard event != .deadline || snapshot.state != .trialActive else { return }
        guard (try? secureStore.string(for: .commercialEntitlementToken)) != nil else { return }
        guard !isSessionNetworkSuspended else {
            hasPendingSessionNetworkRefresh = true
            return
        }
        let now = Date()
        guard CommercialSchedulePolicy.allowsAutomaticRefresh(
            now: now,
            lastAttempt: lastAutomaticRefreshAttempt,
            minimumInterval: ProductPolicy.current.minimumEventRefreshInterval
        ) else { return }
        lastAutomaticRefreshAttempt = now
        Task { [weak self] in
            await self?.refreshEntitlement(announcesSuccess: false)
        }
    }

    func scheduleCurrentDeadline() {
        if usesV2Runtime {
            scheduleV2Deadline(now: snapshot.checkedAt)
            return
        }
        let now = snapshot.checkedAt
        let deadline = CommercialSchedulePolicy.nextDeadline(for: snapshot, now: now)
        runtimeScheduler.scheduleDeadline(deadline, now: now)
    }
}
