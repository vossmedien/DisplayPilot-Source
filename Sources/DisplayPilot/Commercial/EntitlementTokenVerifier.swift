import CryptoKit
import Foundation
enum EntitlementVerificationError: LocalizedError, Equatable {
    case malformedToken
    case invalidHeader
    case invalidPublicKey
    case invalidSignature
    case invalidIssuer
    case invalidAudience
    case invalidProduct
    case unsupportedSchema
    case installationMismatch
    case inconsistentPayload
    case invalidIssuedAt
    case issuedAtInFuture
    case invalidChronology
    case invalidDeviceLimit
    case staleEntitlement
    case clockInvalid

    var errorDescription: String? {
        switch self {
        case .malformedToken: "Die Lizenzantwort ist unvollständig."
        case .invalidHeader: "Der Lizenz-Header ist nicht zulässig."
        case .invalidPublicKey: "Der fest eingebettete Lizenzschlüssel ist ungültig."
        case .invalidSignature: "Die Lizenzsignatur ist ungültig."
        case .invalidIssuer: "Die Lizenz stammt nicht vom erwarteten Dienst."
        case .invalidAudience: "Die Lizenz ist nicht für DisplayPilot macOS bestimmt."
        case .invalidProduct: "Die Lizenz gehört zu einem anderen Produkt."
        case .unsupportedSchema: "Das Lizenzformat wird nicht unterstützt."
        case .installationMismatch: "Die Lizenz gehört zu einer anderen Installation."
        case .inconsistentPayload: "Die signierten Lizenzdaten sind widersprüchlich."
        case .invalidIssuedAt: "Der signierte Ausstellungszeitpunkt ist ungültig."
        case .issuedAtInFuture: "Der signierte Ausstellungszeitpunkt liegt zu weit in der Zukunft."
        case .invalidChronology: "Die signierten Lizenzfristen sind widersprüchlich."
        case .invalidDeviceLimit: "Die Lizenz enthält ein unerwartetes Geräte-Limit."
        case .staleEntitlement: "Ein älterer Lizenzzustand wurde zurückgewiesen."
        case .clockInvalid: "Die Systemzeit ist nicht vertrauenswürdig. Bitte verbinde den Mac zum Aktualisieren."
        }
    }
}

struct VerifiedEntitlementPayload: Equatable, Sendable {
    let claims: CommercialEntitlementClaims
    let issuedAt: Date
    let tokenExpiresAt: Date
    let graceUntil: Date?
    let expiresAt: Date?
}

struct EntitlementTokenVerifier: Sendable {
    let policy: ProductPolicy
    init(policy: ProductPolicy = .current) {
        self.policy = policy
    }

    func verify(
        token: String,
        publicKey: String,
        installationID: String,
        now: Date = Date()
    ) throws -> CommercialAccessSnapshot {
        let payload = try verifySignedPayload(
            token: token,
            publicKey: publicKey,
            installationID: installationID
        )
        return try snapshot(for: payload, now: now)
    }

    func snapshot(
        for payload: VerifiedEntitlementPayload,
        now: Date
    ) throws -> CommercialAccessSnapshot {
        guard payload.issuedAt <= now.addingTimeInterval(policy.maximumFutureSkew) else {
            throw EntitlementVerificationError.issuedAtInFuture
        }
        return CommercialAccessSnapshot(
            state: effectiveState(for: payload, now: now),
            claims: payload.claims,
            checkedAt: now
        )
    }

    func verifySignedPayload(
        token: String,
        publicKey: String,
        installationID: String
    ) throws -> VerifiedEntitlementPayload {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let headerData = Data(base64URLEncoded: String(parts[0])),
              let payloadData = Data(base64URLEncoded: String(parts[1]))
        else { throw EntitlementVerificationError.malformedToken }
        guard let signature = Data(base64URLEncoded: String(parts[2])) else {
            throw EntitlementVerificationError.invalidSignature
        }
        try validateHeader(headerData)
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: Self.publicKeyRawData(publicKey))
        let signedInput = Data("\(parts[0]).\(parts[1])".utf8)
        guard key.isValidSignature(signature, for: signedInput) else {
            throw EntitlementVerificationError.invalidSignature
        }
        guard let raw = try JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
            throw EntitlementVerificationError.malformedToken
        }
        guard raw["iss"] as? String == "displaypilot-commercial" else {
            throw EntitlementVerificationError.invalidIssuer
        }
        let audienceMatches = (raw["aud"] as? String) == "displaypilot-macos"
            || (raw["aud"] as? [String])?.contains("displaypilot-macos") == true
        guard audienceMatches else { throw EntitlementVerificationError.invalidAudience }
        let claims = try JSONDecoder().decode(CommercialEntitlementClaims.self, from: payloadData)
        guard claims.schemaVersion == policy.entitlementSchemaVersion else {
            throw EntitlementVerificationError.unsupportedSchema
        }
        guard claims.productID == policy.productID else { throw EntitlementVerificationError.invalidProduct }
        guard claims.deviceLimit == policy.deviceLimit else { throw EntitlementVerificationError.invalidDeviceLimit }
        guard claims.installationID == installationID else {
            throw EntitlementVerificationError.installationMismatch
        }
        guard raw["sub"] as? String == claims.subject,
              !claims.subject.isEmpty, !claims.nonce.isEmpty
        else { throw EntitlementVerificationError.inconsistentPayload }
        guard let issuedAt = Self.parseDate(claims.issuedAt),
              let jwtIssuedAt = Self.number(raw["iat"]),
              abs(issuedAt.timeIntervalSince1970 - jwtIssuedAt) < 2
        else { throw EntitlementVerificationError.invalidIssuedAt }
        guard let tokenExpiresAt = Self.parseDate(claims.tokenExpiresAt),
              let expiration = Self.number(raw["exp"]),
              abs(tokenExpiresAt.timeIntervalSince1970 - expiration) < 2
        else { throw EntitlementVerificationError.inconsistentPayload }
        let expiresAt = try optionalDate(claims.expiresAt)
        let graceUntil = try optionalDate(claims.graceUntil)
        try validateChronology(
            claims: claims,
            issuedAt: issuedAt,
            expiresAt: expiresAt,
            tokenExpiresAt: tokenExpiresAt,
            graceUntil: graceUntil
        )
        return VerifiedEntitlementPayload(
            claims: claims,
            issuedAt: issuedAt,
            tokenExpiresAt: tokenExpiresAt,
            graceUntil: graceUntil,
            expiresAt: expiresAt
        )
    }

    private func validateHeader(_ data: Data) throws {
        guard let header = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              header["alg"] as? String == "EdDSA",
              header["typ"] as? String == "JWT"
        else { throw EntitlementVerificationError.invalidHeader }
    }

    private func optionalDate(_ value: String?) throws -> Date? {
        guard let value else { return nil }
        guard let date = Self.parseDate(value) else { throw EntitlementVerificationError.invalidChronology }
        return date
    }

    private func validateChronology(
        claims: CommercialEntitlementClaims,
        issuedAt: Date,
        expiresAt: Date?,
        tokenExpiresAt: Date,
        graceUntil: Date?
    ) throws {
        guard tokenExpiresAt >= issuedAt else { throw EntitlementVerificationError.invalidChronology }
        if let graceUntil, graceUntil < tokenExpiresAt {
            throw EntitlementVerificationError.invalidChronology
        }
        if claims.state == .trialActive {
            let maximumTrialExpiry = issuedAt.addingTimeInterval(TimeInterval(policy.trialDays * 24 * 60 * 60))
            guard let expiresAt,
                  expiresAt >= issuedAt,
                  expiresAt <= tokenExpiresAt,
                  expiresAt <= maximumTrialExpiry
            else {
                throw EntitlementVerificationError.invalidChronology
            }
        }
    }

    private func effectiveState(
        for payload: VerifiedEntitlementPayload,
        now: Date
    ) -> CommercialEntitlementState {
        switch payload.claims.state {
        case .trialActive:
            guard let expiry = payload.expiresAt, now < expiry else { return .expired }
            return .trialActive
        case .licensed:
            if now < payload.tokenExpiresAt { return .licensed }
            if let graceUntil = payload.graceUntil, now < graceUntil { return .grace }
            return .expired
        default:
            return payload.claims.state
        }
    }

    static func publicKeyRawData(_ value: String) throws -> Data {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains("BEGIN PUBLIC KEY") {
            guard let decoded = Data(base64Encoded: trimmed) else { throw EntitlementVerificationError.invalidPublicKey }
            if decoded.count == 32 { return decoded }
            let prefix = Data([0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00])
            guard decoded.count == 44, decoded.starts(with: prefix) else { throw EntitlementVerificationError.invalidPublicKey }
            return decoded.suffix(32)
        }
        let base64 = trimmed
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard let spki = Data(base64Encoded: base64), spki.count == 44,
              spki.prefix(12) == Data([0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00])
        else { throw EntitlementVerificationError.invalidPublicKey }
        return spki.suffix(32)
    }

    private static func parseDate(_ value: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) ?? ISO8601DateFormatter().date(from: value)
    }

    private static func number(_ value: Any?) -> TimeInterval? {
        (value as? NSNumber)?.doubleValue
    }
}

private extension Data {
    init?(base64URLEncoded value: String) {
        var base64 = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        guard let decoded = Data(base64Encoded: base64) else { return nil }
        let canonical = decoded.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        guard canonical == value else { return nil }
        self = decoded
    }
}
