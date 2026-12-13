import Foundation

extension CommercialStateStore {
    func persistAndApply(
        _ entitlement: SignedCommercialEntitlement,
        permitsClockRecovery: Bool
    ) throws {
        guard let publicKey = configuration.pinnedEntitlementPublicKey else {
            throw EntitlementVerificationError.invalidPublicKey
        }
        let payload = try verifier.verifySignedPayload(
            token: entitlement.token,
            publicKey: publicKey,
            installationID: installationID
        )
        guard entitlement.claims == payload.claims else {
            throw EntitlementVerificationError.inconsistentPayload
        }
        try rejectEntitlementRollback(issuedAt: payload.issuedAt)
        let now: Date
        do {
            now = try trustedClock.now()
        } catch {
            guard permitsClockRecovery else { throw EntitlementVerificationError.clockInvalid }
            do {
                try trustedClock.recover(withSignedServerTime: payload.issuedAt)
                now = try trustedClock.now()
            } catch {
                throw EntitlementVerificationError.clockInvalid
            }
        }
        let verified = try verifier.snapshot(for: payload, now: now)
        if verified.state.isDefinitiveSignedDeny {
            snapshot = verified
            scheduleCurrentDeadline()
        }
        // Persist the signed payload before advancing the rollback high-water
        // mark. A process interruption between separate Keychain writes must
        // leave either the old pair or a newer payload with the older anchor,
        // never an older payload rejected by a newer anchor.
        try secureStore.setString(entitlement.token, for: .commercialEntitlementToken)
        try secureStore.setString(Self.formatDate(payload.issuedAt), for: .commercialLastIssuedAt)
        try trustedClock.advanceAnchor(to: max(now, payload.issuedAt))
        snapshot = verified
        scheduleCurrentDeadline()
    }

    func reEvaluateCachedEntitlement() {
        guard configuration.enforcesCommerce, configuration.isOperational else { return }
        guard let token = try? secureStore.string(for: .commercialEntitlementToken),
              let publicKey = configuration.pinnedEntitlementPublicKey
        else {
            snapshot = .notStarted()
            scheduleCurrentDeadline()
            return
        }
        do {
            let now = try trustedClock.now()
            let payload = try verifier.verifySignedPayload(
                token: token,
                publicKey: publicKey,
                installationID: installationID
            )
            try rejectEntitlementRollback(issuedAt: payload.issuedAt)
            snapshot = try verifier.snapshot(for: payload, now: now)
        } catch is TrustedClockError {
            snapshot = .clockInvalid()
        } catch EntitlementVerificationError.clockInvalid {
            snapshot = .clockInvalid()
        } catch {
            snapshot = .notStarted()
        }
        scheduleCurrentDeadline()
    }

    func rejectEntitlementRollback(issuedAt: Date) throws {
        guard let stored = try secureStore.string(for: .commercialLastIssuedAt) else { return }
        guard let lastIssuedAt = Self.parseDate(stored) else {
            throw EntitlementVerificationError.staleEntitlement
        }
        guard issuedAt >= lastIssuedAt else { throw EntitlementVerificationError.staleEntitlement }
    }

    static func formatDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    static func parseDate(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }
}
