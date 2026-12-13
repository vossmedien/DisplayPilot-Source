import CryptoKit
import Foundation

public struct LicenseReceiptTokenVerifier: Sendable {
    public init() {}

    public func perpetualReceipt(
        token: String,
        publicKey: String,
        audience: String
    ) throws -> PerpetualLicenseReceiptV2 {
        let verified = try verifiedPayload(
            token: token,
            publicKey: publicKey,
            audience: audience
        )
        let receipt = try JSONDecoder().decode(PerpetualLicenseReceiptV2.self, from: verified.data)
        try validateRegisteredClaims(
            verified.raw,
            subject: "license:\(receipt.licenseID)",
            issuedAt: receipt.issuedAt
        )
        return receipt
    }

    public func trialReceipt(
        token: String,
        publicKey: String,
        audience: String
    ) throws -> TrialReceiptV2 {
        let verified = try verifiedPayload(
            token: token,
            publicKey: publicKey,
            audience: audience
        )
        let receipt = try JSONDecoder().decode(TrialReceiptV2.self, from: verified.data)
        try validateRegisteredClaims(
            verified.raw,
            subject: "trial:\(receipt.trialID)",
            issuedAt: receipt.issuedAt
        )
        return receipt
    }

    public func updateSession(
        token: String,
        publicKey: String,
        audience: String = "displaypilot-update-session"
    ) throws -> UpdateSessionToken {
        let verified = try verifiedPayload(
            token: token,
            publicKey: publicKey,
            audience: audience
        )
        let session = try JSONDecoder().decode(UpdateSessionToken.self, from: verified.data)
        try validateRegisteredClaims(
            verified.raw,
            subject: "license:\(session.licenseID)",
            issuedAt: session.issuedAt
        )
        guard let claimExpiry = number(verified.raw["exp"]),
              let expiry = LicenseDate.parse(session.expiresAt),
              abs(claimExpiry - expiry.timeIntervalSince1970) < 2
        else { throw LicenseCoreError.invalidChronology }
        return session
    }

    private func verifiedPayload(
        token: String,
        publicKey: String,
        audience: String
    ) throws -> (data: Data, raw: [String: Any]) {
        let parts = token.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let headerData = Data(base64URLEncoded: String(parts[0])),
              let payloadData = Data(base64URLEncoded: String(parts[1]))
        else { throw LicenseCoreError.malformedToken }
        guard let signature = Data(base64URLEncoded: String(parts[2])) else {
            throw LicenseCoreError.invalidSignature
        }
        guard let header = try JSONSerialization.jsonObject(with: headerData) as? [String: Any],
              header["alg"] as? String == "EdDSA",
              header["typ"] as? String == "JWT",
              header["crit"] == nil
        else { throw LicenseCoreError.invalidHeader }
        let key = try Curve25519.Signing.PublicKey(rawRepresentation: publicKeyData(publicKey))
        let signedInput = Data("\(parts[0]).\(parts[1])".utf8)
        guard key.isValidSignature(signature, for: signedInput) else {
            throw LicenseCoreError.invalidSignature
        }
        guard let raw = try JSONSerialization.jsonObject(with: payloadData) as? [String: Any] else {
            throw LicenseCoreError.malformedToken
        }
        guard raw["iss"] as? String == "displaypilot-commercial" else {
            throw LicenseCoreError.invalidIssuer
        }
        let audienceMatches = raw["aud"] as? String == audience ||
            (raw["aud"] as? [String])?.contains(audience) == true
        guard audienceMatches else { throw LicenseCoreError.invalidAudience }
        return (payloadData, raw)
    }

    private func validateRegisteredClaims(
        _ raw: [String: Any],
        subject: String,
        issuedAt: String
    ) throws {
        guard raw["sub"] as? String == subject else {
            throw LicenseCoreError.invalidSubject
        }
        guard let issued = LicenseDate.parse(issuedAt),
              let claimIssued = number(raw["iat"]),
              abs(claimIssued - issued.timeIntervalSince1970) < 2
        else { throw LicenseCoreError.invalidChronology }
    }

    private func publicKeyData(_ value: String) throws -> Data {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.contains("BEGIN PUBLIC KEY") {
            guard let raw = Data(base64Encoded: trimmed), raw.count == 32 else {
                throw LicenseCoreError.invalidPublicKey
            }
            return raw
        }
        let base64 = trimmed
            .replacingOccurrences(of: "-----BEGIN PUBLIC KEY-----", with: "")
            .replacingOccurrences(of: "-----END PUBLIC KEY-----", with: "")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        guard let spki = Data(base64Encoded: base64), spki.count == 44,
              spki.prefix(12) == Data([0x30, 0x2a, 0x30, 0x05, 0x06, 0x03, 0x2b, 0x65, 0x70, 0x03, 0x21, 0x00])
        else { throw LicenseCoreError.invalidPublicKey }
        return spki.suffix(32)
    }

    private func number(_ value: Any?) -> TimeInterval? {
        (value as? NSNumber)?.doubleValue
    }
}

private extension Data {
    init?(base64URLEncoded value: String) {
        var base64 = value
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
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
