import Foundation
import LicenseCore

extension CommercialStateStore {
    func prepareV2Receipt(
        _ receipt: CommercialV2ProductReceipt,
        now: Date
    ) throws -> PreparedCommercialV2Receipt {
        switch receipt {
        case .perpetual(let perpetual):
            let validated = try ReceiptValidator().validate(
                perpetual,
                bindingType: .mac,
                bindingID: installationID,
                now: now
            )
            return .perpetual(receipt: perpetual, validated: validated)
        case .trial(let trial):
            let validated = try ReceiptValidator().validate(
                trial,
                bindingID: installationID,
                now: now
            )
            return .trial(receipt: trial, validated: validated)
        }
    }

    func applyPreparedV2Receipt(
        _ preparedReceipt: PreparedCommercialV2Receipt,
        now: Date
    ) throws {
        let receiptIssuedAt: Date
        switch preparedReceipt {
        case .perpetual(let perpetual, let validated):
            receiptIssuedAt = validated.issuedAt
            try applyInstalledReleaseAuthorization(
                InstalledReleasePolicy.authorize(
                    identity: installedReleaseIdentity,
                    access: installedReleaseAccess,
                    for: validated,
                    secureStore: secureStore
                )
            )
            hubTrialActivationCode = nil
            v2AccessState = ProductAccessEvaluator.state(for: validated)
            v2ReceiptSummary = CommercialV2ReceiptSummary(
                kind: "perpetual",
                bindingID: perpetual.bindingID,
                licenseID: perpetual.licenseID,
                trialEndsAt: nil,
                updateEligibleUntil: validated.updateEligibleUntil,
                denyReason: perpetual.denyReason,
                accessMode: perpetual.accessMode
            )
        case .trial(let trial, let validated):
            receiptIssuedAt = validated.issuedAt
            try applyInstalledReleaseAuthorization(
                InstalledReleasePolicy.authorize(
                    identity: installedReleaseIdentity,
                    access: installedReleaseAccess,
                    for: validated,
                    at: now,
                    secureStore: secureStore
                )
            )
            v2AccessState = ProductAccessEvaluator.state(for: validated, at: now)
            hubTrialActivationCode = nil
            v2ReceiptSummary = CommercialV2ReceiptSummary(
                kind: "trial",
                bindingID: trial.bindingID,
                licenseID: nil,
                trialEndsAt: validated.trialEndsAt,
                updateEligibleUntil: nil,
                denyReason: trial.denyReason,
                accessMode: nil
            )
        }
        let candidate = CommercialV2ReceiptHighWater(
            issuedAt: receiptIssuedAt,
            isDefinitiveDeny: preparedReceipt.isDefinitiveDeny
        )
        if let current = v2InMemoryReceiptHighWater {
            if candidate.issuedAt > current.issuedAt
                || (candidate.issuedAt == current.issuedAt && candidate.isDefinitiveDeny) {
                v2InMemoryReceiptHighWater = candidate
            }
        } else {
            v2InMemoryReceiptHighWater = candidate
        }
        snapshot = CommercialAccessSnapshot(
            state: commercialState(for: v2AccessState),
            claims: nil,
            checkedAt: now
        )
    }

    private func applyInstalledReleaseAuthorization(_ access: InstalledReleaseAccessState) {
        guard access != installedReleaseAccess else { return }
        installedReleaseAccess = access
        runtimeAuthorizationDidChange?(allowsApplicationRuntime)
    }

    func commercialState(for access: LicenseAccessState) -> CommercialEntitlementState {
        switch access {
        case .trialActive: .trialActive
        case .trialExpired: .expired
        case .trialDenied: .deactivated
        case .perpetualActive: .licensed
        case .perpetualDenied(let reason):
            switch reason {
            case .refunded: .refunded
            case .revoked: .revoked
            case .deviceDeactivated: .deactivated
            default: .revoked
            }
        case .noReceipt: .trialNotStarted
        }
    }
}

struct CommercialV2ReceiptHighWater: Equatable, Sendable {
    let issuedAt: Date
    let isDefinitiveDeny: Bool
}

enum PreparedCommercialV2Receipt {
    case perpetual(
        receipt: PerpetualLicenseReceiptV2,
        validated: ValidatedPerpetualReceipt
    )
    case trial(
        receipt: TrialReceiptV2,
        validated: ValidatedTrialReceipt
    )

    var isDefinitiveDeny: Bool {
        switch self {
        case .perpetual(let receipt, _): receipt.status == .denied
        case .trial(let receipt, _): receipt.status == .denied
        }
    }
}
