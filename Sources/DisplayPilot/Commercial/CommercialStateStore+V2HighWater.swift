import Foundation
import LicenseCore

extension CommercialStateStore {
    func repairV2RollbackHighWaterIfNeeded(_ candidate: CommercialV2ReceiptHighWater) {
        var shouldPersistV2HighWater = true
        do {
            if let stored = try persistedV2ReceiptHighWater(),
               stored.issuedAt > candidate.issuedAt
                || (stored.issuedAt == candidate.issuedAt
                    && (stored.isDefinitiveDeny || !candidate.isDefinitiveDeny)) {
                shouldPersistV2HighWater = false
            }
        } catch {
            return
        }
        if shouldPersistV2HighWater {
            try? persistV2ReceiptHighWater(candidate)
        }
        do {
            if let legacyValue = try secureStore.string(for: .commercialLastIssuedAt),
               let legacyIssuedAt = Self.parseDate(legacyValue),
               legacyIssuedAt >= candidate.issuedAt {
                return
            }
        } catch {
            return
        }
        try? secureStore.setString(
            Self.formatDate(candidate.issuedAt),
            for: .commercialLastIssuedAt
        )
    }

    func persistedV2ReceiptHighWater() throws -> CommercialV2ReceiptHighWater? {
        var result: CommercialV2ReceiptHighWater?
        if let value = try secureStore.string(for: .commercialReceiptHighWaterV2) {
            let fields = value.split(separator: "|", maxSplits: 1, omittingEmptySubsequences: false)
            guard fields.count == 2,
                  fields[0] == "allow" || fields[0] == "deny",
                  let issuedAt = Self.parseDate(String(fields[1]))
            else { throw EntitlementVerificationError.staleEntitlement }
            result = .init(issuedAt: issuedAt, isDefinitiveDeny: fields[0] == "deny")
        }
        if let legacyValue = try secureStore.string(for: .commercialLastIssuedAt) {
            guard let issuedAt = Self.parseDate(legacyValue) else {
                throw EntitlementVerificationError.staleEntitlement
            }
            let legacy = CommercialV2ReceiptHighWater(
                issuedAt: issuedAt,
                isDefinitiveDeny: false
            )
            if let current = result {
                if legacy.issuedAt > current.issuedAt { result = legacy }
            } else {
                result = legacy
            }
        }
        return result
    }

    func persistV2ReceiptHighWater(_ highWater: CommercialV2ReceiptHighWater) throws {
        let authority = highWater.isDefinitiveDeny ? "deny" : "allow"
        try secureStore.setString(
            "\(authority)|\(Self.formatDate(highWater.issuedAt))",
            for: .commercialReceiptHighWaterV2
        )
    }
}
