import Foundation

enum CommercialEntitlementState: String, Codable, CaseIterable, Sendable {
    case trialNotStarted
    case trialActive
    case grace
    case expired
    case licensed
    case deactivated
    case refunded
    case revoked
    case deviceLimitReached
    case clockInvalid
    case configurationInvalid

    var isDefinitiveSignedDeny: Bool {
        switch self {
        case .deactivated, .refunded, .revoked, .deviceLimitReached:
            true
        default:
            false
        }
    }
}

struct CommercialEntitlementClaims: Codable, Equatable, Sendable {
    let schemaVersion: Int
    let subject: String
    let productID: String
    let state: CommercialEntitlementState
    let issuedAt: String
    let expiresAt: String?
    let graceUntil: String?
    let installationID: String
    let deviceLimit: Int
    let nonce: String
    let tokenExpiresAt: String
}

struct SignedCommercialEntitlement: Codable, Equatable, Sendable {
    let token: String
    let claims: CommercialEntitlementClaims
    let publicKey: String
}

struct CommercialDevice: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let installationID: String
    var label: String
    let activatedAt: String
    let lastSeenAt: String
}

struct CommercialAccessSnapshot: Equatable, Sendable {
    let state: CommercialEntitlementState
    let claims: CommercialEntitlementClaims?
    let checkedAt: Date

    var allowsProductActions: Bool {
        switch state {
        case .trialActive, .grace, .licensed:
            true
        case .trialNotStarted, .expired, .deactivated, .refunded, .revoked,
             .deviceLimitReached, .clockInvalid, .configurationInvalid:
            false
        }
    }

    static func internalAccess(at date: Date = Date()) -> CommercialAccessSnapshot {
        CommercialAccessSnapshot(state: .licensed, claims: nil, checkedAt: date)
    }

    static func notStarted(at date: Date = Date()) -> CommercialAccessSnapshot {
        CommercialAccessSnapshot(state: .trialNotStarted, claims: nil, checkedAt: date)
    }

    static func clockInvalid(at date: Date = Date()) -> CommercialAccessSnapshot {
        CommercialAccessSnapshot(state: .clockInvalid, claims: nil, checkedAt: date)
    }

    static func configurationInvalid(at date: Date = Date()) -> CommercialAccessSnapshot {
        CommercialAccessSnapshot(state: .configurationInvalid, claims: nil, checkedAt: date)
    }
}

struct TrialStartResponse: Codable, Sendable {
    let entitlement: SignedCommercialEntitlement
}

struct LicenseActivationResponse: Codable, Sendable {
    let entitlement: SignedCommercialEntitlement
    let devices: [CommercialDevice]?
}

struct LicenseRestoreResponse: Codable, Sendable {
    let sent: Bool
    let recipient: String
    let count: Int?
}

struct DeviceListResponse: Codable, Sendable {
    let status: String?
    let devices: [CommercialDevice]
    let limit: Int?
}

struct EntitlementRefreshResponse: Codable, Sendable {
    let entitlement: SignedCommercialEntitlement
}
