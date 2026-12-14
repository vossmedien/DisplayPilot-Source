import CryptoKit
import Foundation
@testable import LicenseCore

enum LicenseCoreFixtures {
    static let licenseID = "license-test"
    static let trialID = "trial-test"
    static let purchase = date("2024-02-29T12:00:00Z")
    static let eligibilityEnd = date("2026-02-28T12:00:00Z")
    static let issued = date("2024-02-29T12:00:01Z")

    static func perpetual(
        status: LicenseReceiptStatus = .active,
        denyReason: LicenseReceiptDenyReason? = nil
    ) -> PerpetualLicenseReceiptV2 {
        PerpetualLicenseReceiptV2(
            licenseID: licenseID,
            productID: LicensePolicy.current.productID,
            bindingKind: .mac,
            bindingID: "mac-fixture",
            status: status,
            denyReason: denyReason,
            purchasedAt: LicenseDate.format(purchase),
            updateEligibleUntil: LicenseDate.format(eligibilityEnd),
            issuedAt: LicenseDate.format(issued),
            deviceLimit: 3,
            hubLimit: 1,
            nonce: "receipt-nonce"
        )
    }

    static func trial() -> TrialReceiptV2 {
        let start = date("2026-08-01T10:00:00Z")
        return TrialReceiptV2(
            trialID: trialID,
            productID: LicensePolicy.current.productID,
            bindingID: "mac-fixture",
            status: .active,
            trialStartedAt: LicenseDate.format(start),
            trialEndsAt: LicenseDate.format(start.addingTimeInterval(14 * 86_400)),
            issuedAt: LicenseDate.format(start),
            nonce: "trial-nonce"
        )
    }

    static func updateSession(expiresAt: Date? = nil) -> UpdateSessionToken {
        let start = date("2026-08-20T10:00:00Z")
        return UpdateSessionToken(
            licenseID: licenseID,
            productID: LicensePolicy.current.productID,
            target: .mac,
            bindingKind: .mac,
            bindingID: "mac-fixture",
            scopes: [.appcast, .appDownload],
            issuedAt: LicenseDate.format(start),
            expiresAt: LicenseDate.format(expiresAt ?? start.addingTimeInterval(900)),
            updateEligibleUntil: LicenseDate.format(eligibilityEnd),
            releaseVersion: "2.0.0",
            releaseBuild: 500,
            releasePublishedAt: LicenseDate.format(eligibilityEnd),
            artifactPath: "/downloads/DisplayPilot-2.0.0.zip",
            artifactURL: "https://updates.displaypilot.example/downloads/DisplayPilot-2.0.0.zip",
            manifestSHA256: String(repeating: "a", count: 64),
            artifactSHA256: String(repeating: "b", count: 64),
            artifactSizeBytes: 123_456,
            nonce: "session-nonce"
        )
    }

    static func hubUpdateSession() -> UpdateSessionToken {
        let start = date("2026-08-20T10:00:00Z")
        return UpdateSessionToken(
            licenseID: licenseID,
            productID: LicensePolicy.current.productID,
            target: .hub,
            bindingKind: .hub,
            bindingID: "hub-fixture",
            scopes: [.hubManifest, .hubDownload],
            issuedAt: LicenseDate.format(start),
            expiresAt: LicenseDate.format(start.addingTimeInterval(900)),
            updateEligibleUntil: LicenseDate.format(eligibilityEnd),
            releaseVersion: "2.0.0",
            releaseBuild: 200,
            releasePublishedAt: LicenseDate.format(eligibilityEnd),
            artifactPath: "/hub-downloads/DisplayPilot-Hub-2.0.0.zip",
            artifactURL: "https://updates.displaypilot.example/hub-downloads/DisplayPilot-Hub-2.0.0.zip",
            manifestSHA256: String(repeating: "a", count: 64),
            nonce: "hub-session-nonce"
        )
    }

    static func release(_ publishedAt: String, build: Int) -> ReleaseManifestV2 {
        ReleaseManifestV2(
            publicationStatus: "published",
            version: "2.0.0",
            build: build,
            previousBuild: build - 1,
            releaseTag: "v2.0.0",
            publishedAt: publishedAt,
            minimumSystemVersion: "26.0",
            architectures: ["arm64"],
            releaseNotes: .init(de: "Update", en: "Update"),
            bundle: .init(
                identifier: "de.vossmedien.DisplayPilot",
                shortVersion: "2.0.0",
                build: String(build)
            ),
            provenance: .init(
                sourceCommit: String(repeating: "a", count: 40),
                sourceState: "clean-commit",
                sourceTag: "v2.0.0",
                developerID: "Developer ID Application: Fixture GmbH (ABCDE12345)",
                notarized: true,
                notarizationSubmissionID: "ff3c9732-92ad-4818-855a-c1d68db39603"
            ),
            download: .init(
                available: true,
                fileName: "DisplayPilot-2.0.0.zip",
                url: "https://displaypilot.example/downloads/DisplayPilot-2.0.0.zip",
                sha256: String(repeating: "a", count: 64),
                sizeBytes: 123,
                sparkleEdSignature: Data(repeating: 7, count: 64).base64EncodedString()
            )
        )
    }

    static func date(_ value: String) -> Date {
        LicenseDate.parse(value)!
    }
}

struct SignedTokenFixture {
    let privateKey = Curve25519.Signing.PrivateKey()

    var publicKey: String { privateKey.publicKey.rawRepresentation.base64EncodedString() }

    func sign<T: Encodable>(
        _ claims: T,
        subject: String,
        audience: String,
        issuedAt: Date,
        expiresAt: Date? = nil
    ) throws -> String {
        let claimsData = try JSONEncoder().encode(claims)
        var payload = try JSONSerialization.jsonObject(with: claimsData) as! [String: Any]
        payload["iss"] = "displaypilot-commercial"
        payload["aud"] = audience
        payload["sub"] = subject
        payload["iat"] = issuedAt.timeIntervalSince1970
        if let expiresAt { payload["exp"] = expiresAt.timeIntervalSince1970 }
        let header = try JSONSerialization.data(withJSONObject: ["alg": "EdDSA", "typ": "JWT"])
        let body = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let input = "\(header.base64URL).\(body.base64URL)"
        let signature = try privateKey.signature(for: Data(input.utf8))
        return "\(input).\(signature.base64URL)"
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
