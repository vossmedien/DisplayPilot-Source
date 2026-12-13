import Foundation
import LicenseCore

extension CommercialStateStore {
    func verifyV2Token(
        _ token: String,
        publicKey: String
    ) throws -> CommercialV2ProductReceipt {
        switch try unverifiedReceiptType(token) {
        case "perpetual":
            return .perpetual(try LicenseReceiptTokenVerifier().perpetualReceipt(
                token: token,
                publicKey: publicKey,
                audience: "displaypilot-product-receipt"
            ))
        case "trial":
            return .trial(try LicenseReceiptTokenVerifier().trialReceipt(
                token: token,
                publicKey: publicKey,
                audience: "displaypilot-product-receipt"
            ))
        default:
            throw LicenseCoreError.malformedToken
        }
    }

    func rejectV2ReceiptRollback(
        issuedAt: Date,
        isDefinitiveDeny: Bool,
        publicKey: String
    ) throws {
        do {
            if let persistedHighWater = try persistedV2ReceiptHighWater() {
                try rejectV2ReceiptRollback(
                    issuedAt: issuedAt,
                    isDefinitiveDeny: isDefinitiveDeny,
                    against: persistedHighWater
                )
            }
        } catch EntitlementVerificationError.staleEntitlement {
            throw EntitlementVerificationError.staleEntitlement
        } catch {
            // Storage uncertainty must block an allow, but it must never keep
            // a fresh signed deny from revoking live product actions.
            guard isDefinitiveDeny else { throw error }
        }
        if let inMemoryHighWater = v2InMemoryReceiptHighWater {
            try rejectV2ReceiptRollback(
                issuedAt: issuedAt,
                isDefinitiveDeny: isDefinitiveDeny,
                against: inMemoryHighWater
            )
        }
        do {
            if let fallbackToken = try definitiveDenyStore.token() {
                if fallbackToken == Self.revalidationRequiredInvalidAuthority {
                    guard isCommercialAccessRevalidationQuarantined else {
                        throw CommercialDefinitiveDenyStoreError.invalidToken
                    }
                } else {
                    let fallbackReceipt = try verifyV2Token(
                        fallbackToken,
                        publicKey: publicKey
                    )
                    guard fallbackReceipt.isDefinitiveDeny else {
                        throw CommercialDefinitiveDenyStoreError.invalidToken
                    }
                    try rejectV2ReceiptRollback(
                        issuedAt: issuedAt,
                        isDefinitiveDeny: isDefinitiveDeny,
                        against: .init(
                            issuedAt: try self.issuedAt(for: fallbackReceipt),
                            isDefinitiveDeny: true
                        )
                    )
                }
            }
        } catch EntitlementVerificationError.staleEntitlement {
            throw EntitlementVerificationError.staleEntitlement
        } catch {
            guard isDefinitiveDeny else { throw error }
        }
        do {
            guard let persistedToken = try secureStore.string(for: .commercialProductReceiptV2)
            else { return }
            if persistedToken == Self.revalidationRequiredInvalidAuthority {
                guard isCommercialAccessRevalidationQuarantined else {
                    throw CommercialDefinitiveDenyStoreError.invalidToken
                }
                return
            }
            let persistedReceipt = try verifyV2Token(persistedToken, publicKey: publicKey)
            guard let persistedIssuedAt = LicenseDate.parse(persistedReceipt.issuedAt) else {
                throw LicenseCoreError.invalidDate("issuedAt")
            }
            try rejectV2ReceiptRollback(
                issuedAt: issuedAt,
                isDefinitiveDeny: isDefinitiveDeny,
                against: .init(
                    issuedAt: persistedIssuedAt,
                    isDefinitiveDeny: persistedReceipt.isDefinitiveDeny
                )
            )
        } catch EntitlementVerificationError.staleEntitlement {
            throw EntitlementVerificationError.staleEntitlement
        } catch {
            guard isDefinitiveDeny else { throw error }
        }
    }

    private func rejectV2ReceiptRollback(
        issuedAt: Date,
        isDefinitiveDeny: Bool,
        against highWater: CommercialV2ReceiptHighWater
    ) throws {
        guard issuedAt > highWater.issuedAt
                || (issuedAt == highWater.issuedAt
                    && (isDefinitiveDeny || !highWater.isDefinitiveDeny))
        else {
            throw EntitlementVerificationError.staleEntitlement
        }
    }

    func preferredCachedV2Token(publicKey: String) throws -> String? {
        let persistedToken = try secureStore.string(for: .commercialProductReceiptV2)
        let fallbackToken = try definitiveDenyStore.token()
        guard let fallbackToken else { return persistedToken }
        let fallbackReceipt = try verifyV2Token(fallbackToken, publicKey: publicKey)
        let fallbackPrepared = try prepareV2Receipt(
            fallbackReceipt,
            now: try v2EvaluationTime(
                for: fallbackReceipt,
                issuedAt: try issuedAt(for: fallbackReceipt),
                permitsClockRecovery: false,
                persistsClockAnchor: false
            )
        )
        guard fallbackPrepared.isDefinitiveDeny else {
            throw CommercialDefinitiveDenyStoreError.invalidToken
        }
        guard let persistedToken else { return fallbackToken }
        let persistedReceipt = try verifyV2Token(persistedToken, publicKey: publicKey)
        let persistedIssuedAt = try issuedAt(for: persistedReceipt)
        let fallbackIssuedAt = try issuedAt(for: fallbackReceipt)
        if persistedIssuedAt > fallbackIssuedAt { return persistedToken }
        if persistedIssuedAt == fallbackIssuedAt {
            let persistedPrepared = try prepareV2Receipt(
                persistedReceipt,
                now: try v2EvaluationTime(
                    for: persistedReceipt,
                    issuedAt: persistedIssuedAt,
                    permitsClockRecovery: false,
                    persistsClockAnchor: false
                )
            )
            if !persistedPrepared.isDefinitiveDeny { return fallbackToken }
        }
        return fallbackToken
    }

    func issuedAt(for receipt: CommercialV2ProductReceipt) throws -> Date {
        guard let issuedAt = LicenseDate.parse(receipt.issuedAt) else {
            throw LicenseCoreError.invalidDate("issuedAt")
        }
        return issuedAt
    }

    func v2EvaluationTime(
        for receipt: CommercialV2ProductReceipt,
        issuedAt: Date,
        permitsClockRecovery: Bool,
        persistsClockAnchor: Bool = true
    ) throws -> Date {
        if case .perpetual = receipt {
            // Product use has no time limit. The signed issuance time is a
            // sufficient lower bound for structural validation, while the
            // untrusted wall clock is used only for display metadata.
            return max(issuedAt, Date())
        }
        do {
            if persistsClockAnchor { return try trustedClock.now() }
            return try trustedClock.peek()
        } catch {
            guard permitsClockRecovery else { throw error }
            return issuedAt
        }
    }

    private func unverifiedReceiptType(_ token: String) throws -> String {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let data = Data(commercialBase64URLEncoded: String(parts[1])),
              let object = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["receiptType"] as? String
        else { throw LicenseCoreError.malformedToken }
        return type
    }
}

private extension Data {
    init?(commercialBase64URLEncoded value: String) {
        var base64 = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }
}
