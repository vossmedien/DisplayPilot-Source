import Foundation

public struct LicenseBindingType: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public static let mac = Self(rawValue: "mac")
    public static let hub = Self(rawValue: "hub")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct LicenseReceiptStatus: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public static let active = Self(rawValue: "active")
    public static let denied = Self(rawValue: "denied")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct LicenseReceiptDenyReason: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public static let refunded = Self(rawValue: "refunded")
    public static let revoked = Self(rawValue: "revoked")
    public static let deviceDeactivated = Self(rawValue: "device_deactivated")
    public static let hubDeactivated = Self(rawValue: "hub_deactivated")
    public static let trialMoved = Self(rawValue: "trial_moved")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct LicenseAccessMode: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public static let managedFull = Self(rawValue: "managed-full")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

public struct TrialReceiptStatus: RawRepresentable, Codable, Equatable, Hashable, Sendable {
    public let rawValue: String

    public init(rawValue: String) { self.rawValue = rawValue }
    public static let active = Self(rawValue: "active")
    public static let expired = Self(rawValue: "expired")
    public static let denied = Self(rawValue: "denied")

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Exact native representation of commercial/packages/contracts PerpetualReceiptV2.
public struct PerpetualLicenseReceiptV2: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var receiptType: String
    public var licenseID: String
    public var productID: String
    public var bindingKind: LicenseBindingType
    public var bindingID: String
    public var status: LicenseReceiptStatus
    public var denyReason: LicenseReceiptDenyReason?
    public var accessMode: LicenseAccessMode?
    public var purchasedAt: String
    public var updateEligibleUntil: String
    public var issuedAt: String
    public var deviceLimit: Int
    public var hubLimit: Int
    public var nonce: String

    public init(
        schemaVersion: Int = 2,
        receiptType: String = "perpetual",
        licenseID: String,
        productID: String,
        bindingKind: LicenseBindingType,
        bindingID: String,
        status: LicenseReceiptStatus,
        denyReason: LicenseReceiptDenyReason? = nil,
        accessMode: LicenseAccessMode? = nil,
        purchasedAt: String,
        updateEligibleUntil: String,
        issuedAt: String,
        deviceLimit: Int,
        hubLimit: Int,
        nonce: String
    ) {
        self.schemaVersion = schemaVersion
        self.receiptType = receiptType
        self.licenseID = licenseID
        self.productID = productID
        self.bindingKind = bindingKind
        self.bindingID = bindingID
        self.status = status
        self.denyReason = denyReason
        self.accessMode = accessMode
        self.purchasedAt = purchasedAt
        self.updateEligibleUntil = updateEligibleUntil
        self.issuedAt = issuedAt
        self.deviceLimit = deviceLimit
        self.hubLimit = hubLimit
        self.nonce = nonce
    }
}

/// Exact native representation of commercial/packages/contracts TrialReceiptV2.
public struct TrialReceiptV2: Codable, Equatable, Sendable {
    public var schemaVersion: Int
    public var receiptType: String
    public var trialID: String
    public var productID: String
    public var bindingKind: LicenseBindingType
    public var bindingID: String
    public var status: TrialReceiptStatus
    public var denyReason: LicenseReceiptDenyReason?
    public var trialStartedAt: String
    public var trialEndsAt: String
    public var issuedAt: String
    public var nonce: String

    public init(
        schemaVersion: Int = 2,
        receiptType: String = "trial",
        trialID: String,
        productID: String,
        bindingKind: LicenseBindingType = .mac,
        bindingID: String,
        status: TrialReceiptStatus,
        denyReason: LicenseReceiptDenyReason? = nil,
        trialStartedAt: String,
        trialEndsAt: String,
        issuedAt: String,
        nonce: String
    ) {
        self.schemaVersion = schemaVersion
        self.receiptType = receiptType
        self.trialID = trialID
        self.productID = productID
        self.bindingKind = bindingKind
        self.bindingID = bindingID
        self.status = status
        self.denyReason = denyReason
        self.trialStartedAt = trialStartedAt
        self.trialEndsAt = trialEndsAt
        self.issuedAt = issuedAt
        self.nonce = nonce
    }
}
