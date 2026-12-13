import Foundation
import LicenseCore

extension CommercialStateStore {
    func persistAndApplyV2(
        _ signed: CommercialV2SignedProductReceipt,
        permitsClockRecovery: Bool
    ) throws {
        guard let publicKey = configuration.pinnedEntitlementPublicKey else {
            throw LicenseCoreError.invalidPublicKey
        }
        let verifiedReceipt = try verifyV2Token(signed.token, publicKey: publicKey)
        guard verifiedReceipt == signed.receipt else { throw CommercialV2APIError.invalidResponse }
        guard let issuedAt = LicenseDate.parse(signed.receipt.issuedAt) else {
            throw LicenseCoreError.invalidDate("issuedAt")
        }
        let now = try v2EvaluationTime(
            for: verifiedReceipt,
            issuedAt: issuedAt,
            permitsClockRecovery: permitsClockRecovery,
            persistsClockAnchor: false
        )
        let preparedReceipt = try prepareV2Receipt(verifiedReceipt, now: now)
        try rejectV2ReceiptRollback(
            issuedAt: issuedAt,
            isDefinitiveDeny: preparedReceipt.isDefinitiveDeny,
            publicKey: publicKey
        )
        let receiptHighWater = CommercialV2ReceiptHighWater(
            issuedAt: issuedAt,
            isDefinitiveDeny: preparedReceipt.isDefinitiveDeny
        )
        let appliesDenyImmediately = preparedReceipt.isDefinitiveDeny
        var denyFallbackIsDurable = false
        if appliesDenyImmediately {
            // A verified signed deny is authoritative immediately; a Keychain
            // failure must not leave the previous allow live in this process.
            try applyPreparedV2Receipt(preparedReceipt, now: now)
            scheduleV2Deadline(now: now)
            // The signed deny is not secret. Keep an independent durable copy
            // so a Keychain write failure cannot resurrect an older allow on
            // the next offline launch.
            do {
                try definitiveDenyStore.persist(token: signed.token)
                denyFallbackIsDurable = true
            } catch {
                // The Keychain remains an independent durable authority. If
                // it also fails, retry this store before leaving the deny path.
            }
        }
        // Persist before advancing the non-transactional rollback high-water;
        // reverse order could strand the old receipt behind a newer anchor if
        // the process stops between writes.
        do {
            try secureStore.setString(signed.token, for: .commercialProductReceiptV2)
        } catch {
            let receiptPersistenceError = error
            if appliesDenyImmediately {
                var denyHighWaterIsDurable = false
                do {
                    try persistV2ReceiptHighWater(receiptHighWater)
                    denyHighWaterIsDurable = true
                } catch {}
                if !denyFallbackIsDurable {
                    do {
                        try definitiveDenyStore.persist(token: signed.token)
                        denyFallbackIsDurable = true
                    } catch {}
                }
                var staleAllowWasRemoved = false
                if !denyFallbackIsDurable, !denyHighWaterIsDurable {
                    do {
                        try secureStore.removeValue(for: .commercialProductReceiptV2)
                        staleAllowWasRemoved = true
                    } catch {}
                }
                if !denyFallbackIsDurable,
                   !denyHighWaterIsDurable,
                   !staleAllowWasRemoved {
                    throw CommercialV2DenyPersistenceError.noDurableAuthority
                }
            }
            throw receiptPersistenceError
        }
        try persistV2ReceiptHighWater(receiptHighWater)
        try secureStore.setString(Self.formatDate(issuedAt), for: .commercialLastIssuedAt)
        if case .trial = verifiedReceipt {
            do {
                _ = try trustedClock.peek()
            } catch {
                guard permitsClockRecovery else { throw error }
                try trustedClock.recover(withSignedServerTime: issuedAt)
            }
            try trustedClock.advanceAnchor(to: max(now, issuedAt))
        } else {
            // A permanent product receipt never becomes unusable because an
            // optional wall-clock anchor cannot be written while offline.
            try? trustedClock.advanceAnchor(to: max(now, issuedAt))
        }
        if !appliesDenyImmediately {
            // An allow becomes live only after the signed receipt and every
            // required rollback/clock anchor are durable.
            try definitiveDenyStore.removeToken()
            try applyPreparedV2Receipt(preparedReceipt, now: now)
            scheduleV2Deadline(now: now)
        }
    }

    func reEvaluateCachedV2Receipt() {
        guard configuration.enforcesCommerce, configuration.isOperational, usesV2Runtime else { return }
        guard let publicKey = configuration.pinnedEntitlementPublicKey else {
            v2AccessState = .noReceipt
            v2ReceiptSummary = nil
            snapshot = .notStarted()
            scheduleV2Deadline(now: snapshot.checkedAt)
            return
        }
        do {
            guard let token = try preferredCachedV2Token(publicKey: publicKey) else {
                v2AccessState = .noReceipt
                v2ReceiptSummary = nil
                snapshot = .notStarted()
                scheduleV2Deadline(now: snapshot.checkedAt)
                return
            }
            let receipt = try verifyV2Token(token, publicKey: publicKey)
            guard let issuedAt = LicenseDate.parse(receipt.issuedAt) else {
                throw LicenseCoreError.invalidDate("issuedAt")
            }
            let now = try v2EvaluationTime(
                for: receipt,
                issuedAt: issuedAt,
                permitsClockRecovery: false
            )
            let preparedReceipt = try prepareV2Receipt(receipt, now: now)
            try rejectV2ReceiptRollback(
                issuedAt: issuedAt,
                isDefinitiveDeny: preparedReceipt.isDefinitiveDeny,
                publicKey: publicKey
            )
            // The durable token is also effective high-water. Heal the lookup
            // anchor when possible without making permanent offline access
            // depend on another successful Keychain write.
            repairV2RollbackHighWaterIfNeeded(
                .init(
                    issuedAt: issuedAt,
                    isDefinitiveDeny: preparedReceipt.isDefinitiveDeny
                )
            )
            if !preparedReceipt.isDefinitiveDeny {
                try definitiveDenyStore.removeToken()
            }
            try applyPreparedV2Receipt(preparedReceipt, now: now)
            scheduleV2Deadline(now: now)
        } catch EntitlementVerificationError.staleEntitlement
            where v2InMemoryReceiptHighWater != nil {
            // An applied receipt, especially a deny whose write failed, must
            // not be replaced in memory by an older cached token.
            scheduleV2Deadline(now: snapshot.checkedAt)
        } catch is TrustedClockError {
            v2AccessState = .noReceipt
            snapshot = .clockInvalid()
            scheduleV2Deadline(now: snapshot.checkedAt)
        } catch {
            v2AccessState = .noReceipt
            v2ReceiptSummary = nil
            snapshot = .notStarted()
            scheduleV2Deadline(now: snapshot.checkedAt)
        }
    }

    func scheduleV2Deadline(now: Date) {
        v2DeadlineTask?.cancel()
        v2DeadlineTask = nil
        guard usesV2Runtime,
              case .trialActive(let endsAt) = v2AccessState
        else { return }
        let delay = max(0, endsAt.timeIntervalSince(now))
        v2DeadlineTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.handleRuntimeEvent(.deadline)
        }
    }

}

enum CommercialV2DenyPersistenceError: Error, Equatable {
    case noDurableAuthority
}
