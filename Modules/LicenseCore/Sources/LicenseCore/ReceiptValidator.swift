import Foundation

public struct ValidatedPerpetualReceipt: Equatable, Sendable {
    public let receipt: PerpetualLicenseReceiptV2
    public let purchasedAt: Date
    public let updateEligibleUntil: Date
    public let issuedAt: Date
}

public struct ValidatedTrialReceipt: Equatable, Sendable {
    public let receipt: TrialReceiptV2
    public let issuedAt: Date
    public let trialEndsAt: Date

    public func isActive(at date: Date) -> Bool {
        receipt.status == .active && date >= trialStartedAt && date < trialEndsAt
    }

    public let trialStartedAt: Date
}

public struct ValidatedUpdateSession: Equatable, Sendable {
    public let token: UpdateSessionToken
    public let updateEligibleUntil: Date
    public let issuedAt: Date
    public let expiresAt: Date
}

public struct ReceiptValidator: Sendable {
    public let policy: LicensePolicy

    public init(policy: LicensePolicy = .current) {
        self.policy = policy
    }

    public func validate(
        _ receipt: PerpetualLicenseReceiptV2,
        bindingType: LicenseBindingType,
        bindingID: String,
        now: Date
    ) throws -> ValidatedPerpetualReceipt {
        guard receipt.schemaVersion == 2, receipt.receiptType == "perpetual" else {
            throw LicenseCoreError.unsupportedSchema(receipt.schemaVersion)
        }
        try validateIdentity(
            productID: receipt.productID,
            actualType: receipt.bindingKind,
            actualID: receipt.bindingID,
            expectedType: bindingType,
            expectedID: bindingID
        )
        guard receipt.deviceLimit == policy.maximumActiveMacs,
              receipt.hubLimit == policy.maximumActiveHubs
        else { throw LicenseCoreError.invalidLimits }
        let knownStatus = receipt.status == .active || receipt.status == .denied
        let knownAccessMode = receipt.accessMode == nil || receipt.accessMode == .managedFull
        let knownDenyReason = switch (receipt.bindingKind, receipt.denyReason) {
        case (_, nil): true
        case (.mac, .refunded), (.mac, .revoked), (.mac, .deviceDeactivated): true
        case (.hub, .refunded), (.hub, .revoked), (.hub, .hubDeactivated): true
        default: false
        }
        guard !receipt.licenseID.isEmpty,
              knownStatus,
              knownAccessMode,
              knownDenyReason,
              (receipt.status == .active) == (receipt.denyReason == nil)
        else {
            throw LicenseCoreError.invalidChronology
        }
        let purchasedAt = try date(receipt.purchasedAt, field: "purchasedAt")
        let eligibleUntil = try date(receipt.updateEligibleUntil, field: "updateEligibleUntil")
        let issuedAt = try date(receipt.issuedAt, field: "issuedAt")
        guard purchasedAt <= issuedAt else { throw LicenseCoreError.invalidChronology }
        guard issuedAt <= now.addingTimeInterval(policy.maximumFutureSkew) else {
            throw LicenseCoreError.issuedInFuture
        }
        guard let expected = policy.updateEligibilityEnd(for: purchasedAt),
              abs(expected.timeIntervalSince(eligibleUntil)) < 1
        else { throw LicenseCoreError.updateEligibilityMismatch }
        guard !receipt.nonce.isEmpty else { throw LicenseCoreError.invalidChronology }
        return ValidatedPerpetualReceipt(
            receipt: receipt,
            purchasedAt: purchasedAt,
            updateEligibleUntil: eligibleUntil,
            issuedAt: issuedAt
        )
    }

    public func validate(
        _ receipt: TrialReceiptV2,
        bindingID: String,
        now: Date
    ) throws -> ValidatedTrialReceipt {
        guard receipt.schemaVersion == 2, receipt.receiptType == "trial" else {
            throw LicenseCoreError.unsupportedSchema(receipt.schemaVersion)
        }
        try validateIdentity(
            productID: receipt.productID,
            actualType: receipt.bindingKind,
            actualID: receipt.bindingID,
            expectedType: .mac,
            expectedID: bindingID
        )
        let trialStartedAt = try date(receipt.trialStartedAt, field: "trialStartedAt")
        let trialEndsAt = try date(receipt.trialEndsAt, field: "trialEndsAt")
        let issuedAt = try date(receipt.issuedAt, field: "issuedAt")
        let maximumEnd = trialStartedAt.addingTimeInterval(TimeInterval(policy.trialDays * 86_400))
        let knownStatus = receipt.status == .active || receipt.status == .expired || receipt.status == .denied
        let validDeny = receipt.status == .denied
            ? receipt.denyReason == .trialMoved
            : receipt.denyReason == nil
        guard !receipt.trialID.isEmpty,
              knownStatus,
              validDeny,
              trialStartedAt <= issuedAt,
              issuedAt <= now.addingTimeInterval(policy.maximumFutureSkew),
              abs(trialEndsAt.timeIntervalSince(maximumEnd)) < 1,
              !receipt.nonce.isEmpty
        else { throw LicenseCoreError.invalidChronology }
        return ValidatedTrialReceipt(
            receipt: receipt,
            issuedAt: issuedAt,
            trialEndsAt: trialEndsAt,
            trialStartedAt: trialStartedAt
        )
    }

    public func validate(
        _ token: UpdateSessionToken,
        bindingType: LicenseBindingType,
        bindingID: String,
        requiredScope: UpdateScope,
        now: Date
    ) throws -> ValidatedUpdateSession {
        guard token.schemaVersion == 2, token.sessionType == "update" else {
            throw LicenseCoreError.unsupportedSchema(token.schemaVersion)
        }
        try validateIdentity(
            productID: token.productID,
            actualType: token.bindingKind,
            actualID: token.bindingID,
            expectedType: bindingType,
            expectedID: bindingID
        )
        let artifactPathPattern: String
        switch token.target {
        case .mac:
            guard bindingType == .mac,
                  token.bindingKind == .mac,
                  token.scopes == [.appcast, .appDownload],
                  token.scopes.contains(requiredScope),
                  token.manifestSHA256.map({ matches($0, pattern: #"^[0-9a-f]{64}$"#) }) == true,
                  token.artifactSHA256.map({ matches($0, pattern: #"^[0-9a-f]{64}$"#) }) == true,
                  token.artifactSizeBytes.map({ $0 > 0 && $0 <= 9_007_199_254_740_991 }) == true
            else { throw LicenseCoreError.invalidUpdateScope }
            artifactPathPattern = #"^/downloads/[A-Za-z0-9][A-Za-z0-9._-]*\.zip$"#
        case .hub:
            guard bindingType == .hub,
                  token.bindingKind == .hub,
                  token.scopes == [.hubManifest, .hubDownload],
                  token.scopes.contains(requiredScope),
                  token.manifestSHA256.map({ matches($0, pattern: #"^[0-9a-f]{64}$"#) }) == true,
                  token.artifactSHA256 == nil,
                  token.artifactSizeBytes == nil
            else { throw LicenseCoreError.invalidUpdateScope }
            artifactPathPattern = #"^/hub-downloads/[A-Za-z0-9][A-Za-z0-9._-]*\.zip$"#
        }
        let issuedAt = try date(token.issuedAt, field: "issuedAt")
        let expiresAt = try date(token.expiresAt, field: "expiresAt")
        let eligibleUntil = try date(token.updateEligibleUntil, field: "updateEligibleUntil")
        let releasePublishedAt = try date(token.releasePublishedAt, field: "releasePublishedAt")
        let managedProgramRelease = token.target == .mac && token.accessMode == .managedFull
        let knownAccessMode = token.accessMode == nil || managedProgramRelease
        let artifactURL = URLComponents(string: token.artifactURL)
        guard !token.licenseID.isEmpty,
              knownAccessMode,
              issuedAt <= now.addingTimeInterval(policy.maximumFutureSkew),
              expiresAt > issuedAt,
              abs(expiresAt.timeIntervalSince(issuedAt) - policy.maximumUpdateSessionLifetime) < 1,
              (managedProgramRelease || releasePublishedAt <= eligibleUntil),
              matches(
                token.releaseVersion,
                pattern: #"^(0|[1-9]\d*)\.(0|[1-9]\d*)\.(0|[1-9]\d*)(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?(?:\+[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$"#
              ),
              token.releaseBuild > 0,
              matches(
                token.artifactPath,
                pattern: artifactPathPattern
              ),
              artifactURL?.scheme?.lowercased() == "https",
              artifactURL?.host?.isEmpty == false,
              artifactURL?.user == nil,
              artifactURL?.password == nil,
              artifactURL?.port == nil,
              artifactURL?.query == nil,
              artifactURL?.fragment == nil,
              artifactURL?.path == token.artifactPath,
              !token.nonce.isEmpty
        else { throw LicenseCoreError.invalidChronology }
        guard now < expiresAt else { throw LicenseCoreError.expiredUpdateSession }
        return ValidatedUpdateSession(
            token: token,
            updateEligibleUntil: eligibleUntil,
            issuedAt: issuedAt,
            expiresAt: expiresAt
        )
    }

    private func validateIdentity(
        productID: String,
        actualType: LicenseBindingType,
        actualID: String,
        expectedType: LicenseBindingType,
        expectedID: String
    ) throws {
        guard productID == policy.productID else { throw LicenseCoreError.productMismatch }
        guard actualType == expectedType, actualID == expectedID, !actualID.isEmpty else {
            throw LicenseCoreError.bindingMismatch
        }
    }

    private func date(_ value: String, field: String) throws -> Date {
        guard let parsed = LicenseDate.parse(value) else { throw LicenseCoreError.invalidDate(field) }
        return parsed
    }

    private func matches(_ value: String, pattern: String) -> Bool {
        guard let expression = try? NSRegularExpression(pattern: pattern) else { return false }
        let range = NSRange(value.startIndex..<value.endIndex, in: value)
        return expression.firstMatch(in: value, range: range)?.range == range
    }
}
