import Foundation
import Testing
@testable import LicenseCore

@Suite("Release and update authorization")
struct ReleaseEligibilityTests {
    @Test("Published-at boundary is inclusive")
    func exactBoundary() throws {
        let receipt = try ReceiptValidator().validate(
            LicenseCoreFixtures.perpetual(),
            bindingType: .mac,
            bindingID: "mac-fixture",
            now: LicenseCoreFixtures.issued
        )
        let exact = LicenseCoreFixtures.release(LicenseDate.format(receipt.updateEligibleUntil), build: 500)
        let later = LicenseCoreFixtures.release(
            LicenseDate.format(receipt.updateEligibleUntil.addingTimeInterval(0.001)),
            build: 501
        )

        #expect(ReleaseEligibility.authorization(for: exact, receipt: receipt) == .eligible)
        #expect(ReleaseEligibility.authorization(for: later, receipt: receipt) == .requiresNewLicense)
        #expect(ReleaseEligibility.latestEligibleRelease(in: [later, exact], receipt: receipt) == exact)
    }

    @Test("Release manifest uses numeric build ordering and rejects withheld or inconsistent artifacts")
    func exactReleaseManifest() throws {
        let receipt = try ReceiptValidator().validate(
            LicenseCoreFixtures.perpetual(),
            bindingType: .mac,
            bindingID: "mac-fixture",
            now: LicenseCoreFixtures.issued
        )
        let publishedAt = LicenseDate.format(receipt.updateEligibleUntil)
        let buildNine = LicenseCoreFixtures.release(publishedAt, build: 9)
        let buildTen = LicenseCoreFixtures.release(publishedAt, build: 10)
        #expect(ReleaseEligibility.latestEligibleRelease(in: [buildTen, buildNine], receipt: receipt) == buildTen)

        var withheld = buildTen
        withheld.publicationStatus = "withheld"
        #expect(ReleaseEligibility.authorization(for: withheld, receipt: receipt) == .withheldOrInvalid)

        var mismatched = buildTen
        mismatched.bundle.build = "010"
        #expect(ReleaseEligibility.authorization(for: mismatched, receipt: receipt) == .withheldOrInvalid)

        var unsigned = buildTen
        unsigned.download.sparkleEdSignature = Data(repeating: 7, count: 63).base64EncodedString()
        #expect(ReleaseEligibility.authorization(for: unsigned, receipt: receipt) == .withheldOrInvalid)

        var unsafeURL = buildTen
        unsafeURL.download.url = "https://displaypilot.example/downloads/DisplayPilot-2.0.0.zip?token=secret"
        #expect(ReleaseEligibility.authorization(for: unsafeURL, receipt: receipt) == .withheldOrInvalid)

        var unprovenanced = buildTen
        unprovenanced.provenance.sourceTag = "v2.0.1"
        #expect(ReleaseEligibility.authorization(for: unprovenanced, receipt: receipt) == .withheldOrInvalid)
    }

    @Test("Update session is short-lived, scoped, and binding-specific")
    func updateSession() throws {
        let token = LicenseCoreFixtures.updateSession()
        let now = LicenseCoreFixtures.date("2026-08-20T10:10:00Z")
        let validated = try ReceiptValidator().validate(
            token,
            bindingType: .mac,
            bindingID: "mac-fixture",
            requiredScope: .appcast,
            now: now
        )
        #expect(validated.expiresAt > now)
        #expect(validated.token.manifestSHA256 == String(repeating: "a", count: 64))
        #expect(validated.token.artifactSHA256 == String(repeating: "b", count: 64))
        #expect(validated.token.artifactSizeBytes == 123_456)
        let hubToken = LicenseCoreFixtures.hubUpdateSession()
        let validatedHub = try ReceiptValidator().validate(
            hubToken,
            bindingType: .hub,
            bindingID: "hub-fixture",
            requiredScope: .hubManifest,
            now: now
        )
        #expect(validatedHub.expiresAt > now)
        #expect(validatedHub.token.artifactSHA256 == nil)
        #expect(validatedHub.token.artifactSizeBytes == nil)
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                hubToken,
                bindingType: .hub,
                bindingID: "hub-fixture",
                requiredScope: .appcast,
                now: now
            )
        }
        var wrongTarget = token
        wrongTarget.target = .hub
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                wrongTarget,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appcast,
                now: now
            )
        }
        var wrongScopes = token
        wrongScopes.scopes = [.appDownload, .appcast]
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                wrongScopes,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appcast,
                now: now
            )
        }
        var tamperedManifestHash = hubToken
        tamperedManifestHash.manifestSHA256 = String(repeating: "A", count: 64)
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                tamperedManifestHash,
                bindingType: .hub,
                bindingID: "hub-fixture",
                requiredScope: .hubDownload,
                now: now
            )
        }
        var missingMacManifestHash = token
        missingMacManifestHash.manifestSHA256 = nil
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                missingMacManifestHash,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appcast,
                now: now
            )
        }
        var tamperedArtifactHash = token
        tamperedArtifactHash.artifactSHA256 = String(repeating: "B", count: 64)
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                tamperedArtifactHash,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appDownload,
                now: now
            )
        }
        var missingArtifactHash = token
        missingArtifactHash.artifactSHA256 = nil
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                missingArtifactHash,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appDownload,
                now: now
            )
        }
        var emptyArtifact = token
        emptyArtifact.artifactSizeBytes = 0
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                emptyArtifact,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appDownload,
                now: now
            )
        }
        var unsafeArtifactSize = token
        unsafeArtifactSize.artifactSizeBytes = 9_007_199_254_740_992
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                unsafeArtifactSize,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appDownload,
                now: now
            )
        }
        var hubWithMacArtifactBinding = hubToken
        hubWithMacArtifactBinding.artifactSHA256 = String(repeating: "b", count: 64)
        hubWithMacArtifactBinding.artifactSizeBytes = 123_456
        #expect(throws: LicenseCoreError.invalidUpdateScope) {
            _ = try ReceiptValidator().validate(
                hubWithMacArtifactBinding,
                bindingType: .hub,
                bindingID: "hub-fixture",
                requiredScope: .hubDownload,
                now: now
            )
        }
        #expect(throws: LicenseCoreError.expiredUpdateSession) {
            _ = try ReceiptValidator().validate(
                token,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appDownload,
                now: validated.expiresAt
            )
        }
    }

    @Test("Update session JSON preserves Mac bindings and omits Hub artifact bindings")
    func targetSpecificUpdateSessionJSON() throws {
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let mac = LicenseCoreFixtures.updateSession()
        let hub = LicenseCoreFixtures.hubUpdateSession()

        let macData = try encoder.encode(mac)
        let hubData = try encoder.encode(hub)
        #expect(try decoder.decode(UpdateSessionToken.self, from: macData) == mac)
        #expect(try decoder.decode(UpdateSessionToken.self, from: hubData) == hub)

        let macObject = try #require(JSONSerialization.jsonObject(with: macData) as? [String: Any])
        #expect(macObject["manifestSHA256"] as? String == String(repeating: "a", count: 64))
        #expect(macObject["artifactSHA256"] as? String == String(repeating: "b", count: 64))
        #expect((macObject["artifactSizeBytes"] as? NSNumber)?.intValue == 123_456)

        let hubObject = try #require(JSONSerialization.jsonObject(with: hubData) as? [String: Any])
        #expect(hubObject["manifestSHA256"] as? String == String(repeating: "a", count: 64))
        #expect(hubObject["artifactSHA256"] == nil)
        #expect(hubObject["artifactSizeBytes"] == nil)
    }

    @Test("Only an explicit managed Mac session can authorize a release after the fixed window")
    func managedProgramUpdateSession() throws {
        let now = LicenseCoreFixtures.date("2026-08-20T10:10:00Z")
        var ordinary = LicenseCoreFixtures.updateSession()
        ordinary.releasePublishedAt = "2026-08-20T10:00:00Z"
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try ReceiptValidator().validate(
                ordinary,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appcast,
                now: now
            )
        }

        var managed = ordinary
        managed.accessMode = .managedFull
        let validated = try ReceiptValidator().validate(
            managed,
            bindingType: .mac,
            bindingID: "mac-fixture",
            requiredScope: .appcast,
            now: now
        )
        #expect(validated.token.accessMode == .managedFull)

        managed.accessMode = LicenseAccessMode(rawValue: "unknown")
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try ReceiptValidator().validate(
                managed,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appcast,
                now: now
            )
        }
    }

    @Test("An overlong update session is rejected")
    func overlongSession() throws {
        let expiry = LicenseCoreFixtures.date("2026-08-20T10:15:01Z")
        let token = LicenseCoreFixtures.updateSession(expiresAt: expiry)
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try ReceiptValidator().validate(
                token,
                bindingType: .mac,
                bindingID: "mac-fixture",
                requiredScope: .appcast,
                now: LicenseCoreFixtures.date("2026-08-20T10:01:00Z")
            )
        }
    }
}
