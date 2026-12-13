import Foundation

public enum HubSecretError: Error, Equatable, Sendable {
    case invalidDeviceToken
    case invalidPairingCode
    case invalidShareToken
    case invalidPassword
    case credentialMissing
    case adminAuthorizationUnavailable
}

/// Opaque secret material intentionally has no Codable or public raw-value
/// conformance. Keychain adapters can access it only through the explicitly
/// named escape hatch.
public struct HubOpaqueSecret: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let storage: String

    public init(unsafeRawValue: String) {
        self.storage = unsafeRawValue
    }

    public var description: String { "<redacted>" }
    public var debugDescription: String { "<redacted>" }

    public func withUnsafeSecretValue<Result>(
        _ operation: (String) throws -> Result
    ) rethrows -> Result {
        try operation(storage)
    }

    internal var unsafeAuthorizationValue: String { storage }
}

public struct HubPairingCode: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let secret: HubOpaqueSecret

    public init(_ value: String) throws {
        let compact = value.uppercased().replacingOccurrences(of: "-", with: "")
        let alphabet = CharacterSet(charactersIn: "ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
        guard compact.count == 8,
              compact.unicodeScalars.allSatisfy(alphabet.contains)
        else { throw HubSecretError.invalidPairingCode }
        self.secret = HubOpaqueSecret(unsafeRawValue: compact)
    }

    public var description: String { "<redacted-pairing-code>" }
    public var debugDescription: String { description }
    internal var requestValue: String { secret.unsafeAuthorizationValue }
}

public struct HubDeviceToken: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let secret: HubOpaqueSecret

    public init(_ value: String) throws {
        guard value.hasPrefix("dph_"), (40 ... 128).contains(value.count) else {
            throw HubSecretError.invalidDeviceToken
        }
        self.secret = HubOpaqueSecret(unsafeRawValue: value)
    }

    public var description: String { "<redacted-device-token>" }
    public var debugDescription: String { description }

    public func withUnsafeSecretValue<Result>(
        _ operation: (String) throws -> Result
    ) rethrows -> Result {
        try secret.withUnsafeSecretValue(operation)
    }

    internal var authorizationHeader: String { "Bearer \(secret.unsafeAuthorizationValue)" }
}

public struct HubShareToken: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let secret: HubOpaqueSecret

    public init(_ value: String) throws {
        guard value.hasPrefix("dps_"), (40 ... 128).contains(value.count) else {
            throw HubSecretError.invalidShareToken
        }
        self.secret = HubOpaqueSecret(unsafeRawValue: value)
    }

    public var description: String { "<redacted-share-token>" }
    public var debugDescription: String { description }

    public func withUnsafeSecretValue<Result>(
        _ operation: (String) throws -> Result
    ) rethrows -> Result {
        try secret.withUnsafeSecretValue(operation)
    }
}

public struct HubSecretPassword: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    private let secret: HubOpaqueSecret

    public init(_ value: String, minimumLength: Int = 1) throws {
        guard value.count >= minimumLength, value.count <= 256 else {
            throw HubSecretError.invalidPassword
        }
        self.secret = HubOpaqueSecret(unsafeRawValue: value)
    }

    public var description: String { "<redacted-password>" }
    public var debugDescription: String { description }
    internal var requestValue: String { secret.unsafeAuthorizationValue }
}

/// The complete credential is secret-store-only and deliberately not Codable.
/// The Hub owns its lifetime: it remains valid until the Hub revokes or rotates
/// it. The native client must not invent a shorter offline lease because the
/// v1 pairing contract intentionally has no refresh endpoint.
public struct HubDeviceCredential: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let token: HubDeviceToken

    public init(token: HubDeviceToken) {
        self.token = token
    }

    public var description: String { "HubDeviceCredential(<redacted>)" }
    public var debugDescription: String { description }

    internal var authorizationHeader: String { token.authorizationHeader }
}

public protocol HubSecretStore: Sendable {
    func loadDeviceCredential(endpointID: String) async throws -> HubDeviceCredential?
    func replaceDeviceCredential(_ credential: HubDeviceCredential, endpointID: String) async throws
    func removeDeviceCredential(endpointID: String) async throws
}

public enum HubAuthorizationScope: Equatable, Sendable {
    case publicEndpoint
    case device
    case adminRead
    case adminWrite
}

/// Browser-admin endpoints use HttpOnly cookies and, for writes, Origin/CSRF.
/// The app layer can bridge its authenticated URLSession here without exposing
/// those values to Codable settings.
public protocol HubAdminAuthorizing: Sendable {
    func headers(for endpoint: HubEndpoint, write: Bool) async throws -> [String: String]
}

public struct UnavailableHubAdminAuthorizer: HubAdminAuthorizing {
    public init() {}

    public func headers(for endpoint: HubEndpoint, write: Bool) async throws -> [String: String] {
        throw HubSecretError.adminAuthorizationUnavailable
    }
}

/// Supplies the Origin and double-submit CSRF header for an already
/// authenticated URLSession cookie jar. It does not contain or serialize the
/// HttpOnly admin session cookie.
public struct HubCSRFAdminAuthorizer: HubAdminAuthorizing, CustomStringConvertible {
    private let csrfToken: HubOpaqueSecret

    public init(csrfToken: HubOpaqueSecret) {
        self.csrfToken = csrfToken
    }

    public var description: String { "HubCSRFAdminAuthorizer(<redacted>)" }

    public func headers(for endpoint: HubEndpoint, write: Bool) async throws -> [String: String] {
        guard write else { return [:] }
        var components = URLComponents(url: endpoint.baseURL, resolvingAgainstBaseURL: false)
        components?.path = ""
        guard let origin = components?.string else { throw HubClientError.invalidResponse }
        return [
            "Origin": origin,
            "X-CSRF-Token": csrfToken.unsafeAuthorizationValue
        ]
    }
}

public protocol HubClock: Sendable {
    func now() -> Date
}

public struct SystemHubClock: HubClock {
    public init() {}
    public func now() -> Date { Date() }
}
