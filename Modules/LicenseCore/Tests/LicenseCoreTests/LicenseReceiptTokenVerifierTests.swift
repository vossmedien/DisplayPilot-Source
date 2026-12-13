import Foundation
import Testing
@testable import LicenseCore

@Suite("Signed receipt transport")
struct LicenseReceiptTokenVerifierTests {
    @Test("Perpetual receipts verify Ed25519 signature and registered claims")
    func perpetualReceipt() throws {
        let fixture = SignedTokenFixture()
        let receipt = LicenseCoreFixtures.perpetual()
        let token = try fixture.sign(
            receipt,
            subject: "license:\(receipt.licenseID)",
            audience: "displaypilot-product-receipt",
            issuedAt: LicenseCoreFixtures.issued
        )

        let decoded = try LicenseReceiptTokenVerifier().perpetualReceipt(
            token: token,
            publicKey: fixture.publicKey,
            audience: "displaypilot-product-receipt"
        )

        #expect(decoded == receipt)
    }

    @Test("Signature tampering fails closed")
    func tampering() throws {
        let fixture = SignedTokenFixture()
        let receipt = LicenseCoreFixtures.perpetual()
        let token = try fixture.sign(
            receipt,
            subject: "license:\(receipt.licenseID)",
            audience: "displaypilot-product-receipt",
            issuedAt: LicenseCoreFixtures.issued
        )
        var parts = token.split(separator: ".").map(String.init)
        var signature = Array(parts[2])
        signature[0] = signature[0] == "A" ? "B" : "A"
        parts[2] = String(signature)
        let tampered = parts.joined(separator: ".")

        #expect(throws: LicenseCoreError.invalidSignature) {
            _ = try LicenseReceiptTokenVerifier().perpetualReceipt(
                token: tampered,
                publicKey: fixture.publicKey,
                audience: "displaypilot-product-receipt"
            )
        }
    }

    @Test("Non-canonical Base64URL signature aliases fail closed")
    func nonCanonicalSignatureEncoding() throws {
        let fixture = SignedTokenFixture()
        let receipt = LicenseCoreFixtures.perpetual()
        let token = try fixture.sign(
            receipt,
            subject: "license:\(receipt.licenseID)",
            audience: "displaypilot-product-receipt",
            issuedAt: LicenseCoreFixtures.issued
        )
        var parts = token.split(separator: ".").map(String.init)
        var signature = Array(parts[2])
        let aliases: [Character: Character] = ["A": "B", "Q": "R", "g": "h", "w": "x"]
        let lastIndex = try #require(signature.indices.last)
        signature[lastIndex] = try #require(aliases[signature[lastIndex]])
        parts[2] = String(signature)

        #expect(throws: LicenseCoreError.invalidSignature) {
            _ = try LicenseReceiptTokenVerifier().perpetualReceipt(
                token: parts.joined(separator: "."),
                publicKey: fixture.publicKey,
                audience: "displaypilot-product-receipt"
            )
        }
    }

    @Test("Trial receipt subject and audience are exact")
    func trialReceipt() throws {
        let fixture = SignedTokenFixture()
        let receipt = LicenseCoreFixtures.trial()
        let start = try #require(LicenseDate.parse(receipt.issuedAt))
        let token = try fixture.sign(
            receipt,
            subject: "trial:\(receipt.trialID)",
            audience: "displaypilot-product-receipt",
            issuedAt: start
        )

        #expect(
            try LicenseReceiptTokenVerifier().trialReceipt(
                token: token,
                publicKey: fixture.publicKey,
                audience: "displaypilot-product-receipt"
            ) == receipt
        )
        #expect(throws: LicenseCoreError.invalidAudience) {
            _ = try LicenseReceiptTokenVerifier().trialReceipt(
                token: token,
                publicKey: fixture.publicKey,
                audience: "displaypilot-product-receipt-wrong"
            )
        }
    }

    @Test("Update session transport binds exp to the signed model")
    func updateSession() throws {
        let fixture = SignedTokenFixture()
        let session = LicenseCoreFixtures.updateSession()
        let issued = try #require(LicenseDate.parse(session.issuedAt))
        let expiry = try #require(LicenseDate.parse(session.expiresAt))
        let token = try fixture.sign(
            session,
            subject: "license:\(session.licenseID)",
            audience: "displaypilot-update-session",
            issuedAt: issued,
            expiresAt: expiry
        )

        #expect(
            try LicenseReceiptTokenVerifier().updateSession(
                token: token,
                publicKey: fixture.publicKey
            ) == session
        )
    }
}
