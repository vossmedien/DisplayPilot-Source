import Foundation

public enum ProductCapability: String, Codable, CaseIterable, Sendable {
    case readExistingData
    case exportExistingData
    case createRecording
    case editProject
    case transcribeOrAnalyze
    case uploadToHub
    case createPublicShare
}

public enum LicenseAccessState: Equatable, Sendable {
    case trialActive(endsAt: Date)
    case trialExpired(endedAt: Date)
    case trialDenied(reason: LicenseReceiptDenyReason)
    case perpetualActive(licenseID: String)
    case perpetualDenied(reason: LicenseReceiptDenyReason)
    case noReceipt
}

public enum ProductAccessEvaluator {
    public static func state(for receipt: ValidatedTrialReceipt, at date: Date) -> LicenseAccessState {
        if receipt.receipt.status == .denied {
            return .trialDenied(reason: receipt.receipt.denyReason ?? .trialMoved)
        }
        return receipt.isActive(at: date)
            ? .trialActive(endsAt: receipt.trialEndsAt)
            : .trialExpired(endedAt: receipt.trialEndsAt)
    }

    public static func state(for receipt: ValidatedPerpetualReceipt) -> LicenseAccessState {
        if receipt.receipt.status == .active {
            return .perpetualActive(licenseID: receipt.receipt.licenseID)
        }
        return .perpetualDenied(reason: receipt.receipt.denyReason ?? .revoked)
    }

    public static func allows(_ capability: ProductCapability, state: LicenseAccessState) -> Bool {
        switch capability {
        case .readExistingData, .exportExistingData:
            true
        case .createRecording, .editProject, .transcribeOrAnalyze, .uploadToHub, .createPublicShare:
            switch state {
            case .trialActive, .perpetualActive: true
            case .trialExpired, .trialDenied, .perpetualDenied, .noReceipt: false
            }
        }
    }
}
