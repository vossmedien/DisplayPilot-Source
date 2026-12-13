import Foundation
import LicenseCore

enum CommercialV2ProductReceipt: Codable, Equatable, Sendable {
    case perpetual(PerpetualLicenseReceiptV2)
    case trial(TrialReceiptV2)

    private enum CodingKeys: String, CodingKey { case receiptType }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .receiptType) {
        case "perpetual": self = .perpetual(try PerpetualLicenseReceiptV2(from: decoder))
        case "trial": self = .trial(try TrialReceiptV2(from: decoder))
        default: throw DecodingError.dataCorruptedError(
            forKey: .receiptType,
            in: container,
            debugDescription: "Unsupported V2 receipt type"
        )
        }
    }

    func encode(to encoder: any Encoder) throws {
        switch self {
        case .perpetual(let receipt): try receipt.encode(to: encoder)
        case .trial(let receipt): try receipt.encode(to: encoder)
        }
    }

    var issuedAt: String {
        switch self {
        case .perpetual(let receipt): receipt.issuedAt
        case .trial(let receipt): receipt.issuedAt
        }
    }

    var isDefinitiveDeny: Bool {
        switch self {
        case .perpetual(let receipt): receipt.status == .denied
        case .trial(let receipt): receipt.status == .denied
        }
    }
}

struct CommercialV2SignedProductReceipt: Codable, Equatable, Sendable {
    let token: String
    let receipt: CommercialV2ProductReceipt
    let publicKey: String
}

struct CommercialV2TrialResponse: Codable, Sendable {
    let receipt: CommercialV2SignedProductReceipt
}

struct CommercialV2ManagedFullAccessResponse: Codable, Sendable {
    let receipt: CommercialV2SignedProductReceipt
}

struct CommercialV2HubTrialCode: Codable, Equatable, Sendable {
    let code: String
    let expiresAt: String
}

struct CommercialV2ActivationResponse: Codable, Sendable {
    let receipt: CommercialV2SignedProductReceipt
    let devices: [CommercialDevice]
}

struct CommercialV2RefreshResponse: Codable, Sendable {
    let receipt: CommercialV2SignedProductReceipt
    let error: String?
}

struct CommercialV2DeviceListResponse: Codable, Sendable {
    let status: String?
    let devices: [CommercialDevice]
    let limit: Int?
}

struct CommercialV2SignedUpdateSession: Codable, Equatable, Sendable {
    let token: String
    let session: UpdateSessionToken
}

struct CommercialV2UpdateSessionResponse: Codable, Equatable, Sendable {
    enum ReleaseSelection: String, Codable, Equatable, Sendable {
        case latest
        case lastEligible = "last-eligible"
    }

    let updateSession: CommercialV2SignedUpdateSession
    let appcastPath: String
    let downloadPath: String
    let releaseSelection: ReleaseSelection?
    let latestReleaseRequiresNewLicense: Bool?
    let sparkleEdSignature: String?

    init(
        updateSession: CommercialV2SignedUpdateSession,
        appcastPath: String,
        downloadPath: String,
        releaseSelection: ReleaseSelection? = nil,
        latestReleaseRequiresNewLicense: Bool? = nil,
        sparkleEdSignature: String? = nil
    ) {
        self.updateSession = updateSession
        self.appcastPath = appcastPath
        self.downloadPath = downloadPath
        self.releaseSelection = releaseSelection
        self.latestReleaseRequiresNewLicense = latestReleaseRequiresNewLicense
        self.sparkleEdSignature = sparkleEdSignature
    }
}

typealias CommercialV2ReleaseCatalog = ReleaseManifestV2

struct CommercialV2ReceiptSummary: Equatable, Sendable {
    var kind: String
    var bindingID: String
    var licenseID: String?
    var trialEndsAt: Date?
    var updateEligibleUntil: Date?
    var denyReason: LicenseReceiptDenyReason?
    var accessMode: LicenseAccessMode?
}
