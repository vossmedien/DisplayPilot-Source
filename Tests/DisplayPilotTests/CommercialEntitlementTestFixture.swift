import CryptoKit
import Foundation
@testable import DisplayPilot

struct CommercialEntitlementTestFixture {
    let privateKey: Curve25519.Signing.PrivateKey

    init(privateKey: Curve25519.Signing.PrivateKey = Curve25519.Signing.PrivateKey()) {
        self.privateKey = privateKey
    }

    var publicKey: String {
        privateKey.publicKey.rawRepresentation.base64EncodedString()
    }

    func entitlement(
        state: CommercialEntitlementState,
        installationID: String,
        issuedAt: Date,
        expiresAt: Date? = nil,
        tokenExpiresAt: Date,
        graceUntil: Date? = nil,
        schemaVersion: Int = ProductPolicy.current.entitlementSchemaVersion,
        productID: String = ProductPolicy.current.productID,
        deviceLimit: Int = ProductPolicy.current.deviceLimit,
        jwtIssuedAt: Date? = nil,
        includesJWTIssuedAt: Bool = true,
        algorithm: String = "EdDSA",
        outerClaims: CommercialEntitlementClaims? = nil
    ) throws -> SignedCommercialEntitlement {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let claims = CommercialEntitlementClaims(
            schemaVersion: schemaVersion,
            subject: "license_test",
            productID: productID,
            state: state,
            issuedAt: formatter.string(from: issuedAt),
            expiresAt: expiresAt.map(formatter.string(from:)),
            graceUntil: graceUntil.map(formatter.string(from:)),
            installationID: installationID,
            deviceLimit: deviceLimit,
            nonce: UUID().uuidString,
            tokenExpiresAt: formatter.string(from: tokenExpiresAt)
        )
        var payload: [String: Any] = [
            "iss": "displaypilot-commercial",
            "aud": "displaypilot-macos",
            "sub": claims.subject,
            "exp": tokenExpiresAt.timeIntervalSince1970,
            "schemaVersion": claims.schemaVersion,
            "subject": claims.subject,
            "productID": claims.productID,
            "state": claims.state.rawValue,
            "issuedAt": claims.issuedAt,
            "installationID": claims.installationID,
            "deviceLimit": claims.deviceLimit,
            "nonce": claims.nonce,
            "tokenExpiresAt": claims.tokenExpiresAt,
            "expiresAt": claims.expiresAt ?? NSNull(),
            "graceUntil": claims.graceUntil ?? NSNull()
        ]
        if includesJWTIssuedAt {
            payload["iat"] = (jwtIssuedAt ?? issuedAt).timeIntervalSince1970
        }
        let header = try JSONSerialization.data(withJSONObject: ["alg": algorithm, "typ": "JWT"])
        let body = try JSONSerialization.data(withJSONObject: payload)
        let signingInput = "\(header.entitlementBase64URL).\(body.entitlementBase64URL)"
        let signature = try privateKey.signature(for: Data(signingInput.utf8))
        return SignedCommercialEntitlement(
            token: "\(signingInput).\(signature.entitlementBase64URL)",
            claims: outerClaims ?? claims,
            publicKey: publicKey
        )
    }
}

extension Data {
    var entitlementBase64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    init?(entitlementBase64URL value: String) {
        var base64 = value.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        self.init(base64Encoded: base64)
    }
}
