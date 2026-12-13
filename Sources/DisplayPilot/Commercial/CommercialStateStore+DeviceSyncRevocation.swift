import Foundation

extension CommercialStateStore {
    static let revalidationRequiredInvalidAuthority =
        "displaypilot-commercial-revalidation-required-v1"

    func initializeCommercialAccessRevalidationQuarantine() {
        do {
            isCommercialAccessRevalidationQuarantined =
                try accessRevalidationMarkerStore.isRequired()
        } catch {
            // An unreadable marker must not resurrect a cached allow.
            isCommercialAccessRevalidationQuarantined = true
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
        guard usesV2Runtime else { return }
        let persistedAuthority = try? secureStore.string(for: .commercialProductReceiptV2)
        let fallbackAuthority = try? definitiveDenyStore.token()
        if persistedAuthority == Self.revalidationRequiredInvalidAuthority
            || fallbackAuthority == Self.revalidationRequiredInvalidAuthority {
            isCommercialAccessRevalidationQuarantined = true
        }
    }

    func revalidateCommercialAccessAfterDeviceSyncRevocation() async {
        guard configuration.enforcesCommerce, configuration.isOperational else { return }
        do {
            // Persist before any network suspension, cancellation, or process
            // exit can leave the old cached allow usable after a restart.
            try accessRevalidationMarkerStore.markRequired()
        } catch {
            let markerError = error
            isCommercialAccessRevalidationQuarantined = true
            discardCachedCommercialAuthorityAfterMarkerPersistenceFailure(
                markerError: markerError
            )
            hasPendingForcedEntitlementRevalidation = true
            _ = resumePendingForcedEntitlementRevalidationIfPossible()
            return
        }
        isCommercialAccessRevalidationQuarantined = true
        guard !isWorking,
              !isSessionNetworkSuspended,
              !isForcedEntitlementRevalidationInFlight,
              !isForcedEntitlementRevalidationScheduled
        else {
            hasPendingForcedEntitlementRevalidation = true
            return
        }
        await performForcedCommercialAccessRevalidation()
    }

    private func discardCachedCommercialAuthorityAfterMarkerPersistenceFailure(
        markerError: any Error
    ) {
        let authorityKey: SecureSettingKey = usesV2Runtime
            ? .commercialProductReceiptV2
            : .commercialEntitlementToken
        do {
            try secureStore.removeValue(for: authorityKey)
            applyDiscardedCommercialAuthorityState()
            lastError = PrivacyRedactor.redactSensitiveText(markerError.localizedDescription)
        } catch {
            let removalError = error
            var emergencyAuthorityIsDurable = false
            do {
                try secureStore.setString(
                    Self.revalidationRequiredInvalidAuthority,
                    for: authorityKey
                )
                emergencyAuthorityIsDurable = true
            } catch {}
            if usesV2Runtime {
                do {
                    try definitiveDenyStore.persist(
                        token: Self.revalidationRequiredInvalidAuthority
                    )
                    emergencyAuthorityIsDurable = true
                } catch {}
            }
            if emergencyAuthorityIsDurable {
                applyDiscardedCommercialAuthorityState()
            }
            let markerDescription = PrivacyRedactor.redactSensitiveText(
                markerError.localizedDescription
            )
            let removalDescription = PrivacyRedactor.redactSensitiveText(
                removalError.localizedDescription
            )
            lastError = "\(markerDescription) \(removalDescription)"
        }
    }

    private func applyDiscardedCommercialAuthorityState() {
        if usesV2Runtime {
            v2AccessState = .noReceipt
            v2ReceiptSummary = nil
        }
        snapshot = .notStarted()
        scheduleCurrentDeadline()
    }

    private func performForcedCommercialAccessRevalidation() async {
        isForcedEntitlementRevalidationInFlight = true
        defer {
            isForcedEntitlementRevalidationInFlight = false
            _ = resumePendingForcedEntitlementRevalidationIfPossible()
        }
        if usesV2Runtime {
            // Do not re-apply the cached allow after the relay reported a
            // revocation. Only a fresh signed server response may lift quarantine.
            let receipt = try? secureStore.string(for: .commercialProductReceiptV2)
            let hasReceipt = receipt != nil
                && receipt != Self.revalidationRequiredInvalidAuthority
            if !hasReceipt, configuration.managedFullAccessBootstrap {
                await claimManagedFullAccessV2()
            } else {
                await refreshV2Receipt(announcesSuccess: false)
            }
        } else {
            await refreshEntitlement(announcesSuccess: false)
        }
    }

    func resolveCommercialAccessRevalidationQuarantine() throws {
        guard isCommercialAccessRevalidationQuarantined else { return }
        guard !hasPendingForcedEntitlementRevalidation,
              !isForcedEntitlementRevalidationScheduled
        else { return }
        try accessRevalidationMarkerStore.clearRequired()
        isCommercialAccessRevalidationQuarantined = false
        if usesV2Runtime, !configuration.managedFullAccessBootstrap {
            runtimeScheduler.stop()
        }
    }

    @discardableResult
    func resumePendingForcedEntitlementRevalidationIfPossible() -> Bool {
        guard hasPendingForcedEntitlementRevalidation else { return false }
        guard !isSessionNetworkSuspended,
              !isWorking,
              !isForcedEntitlementRevalidationInFlight,
              !isForcedEntitlementRevalidationScheduled
        else { return true }

        hasPendingForcedEntitlementRevalidation = false
        // A forced status check subsumes a queued scheduler refresh and must
        // not be delayed by the normal event-refresh throttle.
        hasPendingSessionNetworkRefresh = false
        isForcedEntitlementRevalidationScheduled = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.isForcedEntitlementRevalidationScheduled = false
            guard !self.isSessionNetworkSuspended, !self.isWorking else {
                self.hasPendingForcedEntitlementRevalidation = true
                return
            }
            await self.performForcedCommercialAccessRevalidation()
        }
        return true
    }
}
