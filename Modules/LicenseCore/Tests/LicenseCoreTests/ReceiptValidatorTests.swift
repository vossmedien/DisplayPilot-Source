import Foundation
import Testing
@testable import LicenseCore

@Suite("Perpetual and trial receipts")
struct ReceiptValidatorTests {
    private let validator = ReceiptValidator()

    @Test("Twenty-four calendar months handle leap-day purchases in UTC")
    func calendarMonths() {
        #expect(
            LicensePolicy.current.updateEligibilityEnd(for: LicenseCoreFixtures.purchase) ==
                LicenseCoreFixtures.eligibilityEnd
        )
    }

    @Test("A purchase receipt never expires for product use")
    func perpetualUse() throws {
        let receipt = try validator.validate(
            LicenseCoreFixtures.perpetual(),
            bindingType: .mac,
            bindingID: "mac-fixture",
            now: LicenseCoreFixtures.date("2050-01-01T00:00:00Z")
        )

        #expect(ProductAccessEvaluator.state(for: receipt) == .perpetualActive(licenseID: LicenseCoreFixtures.licenseID))
        #expect(ProductAccessEvaluator.allows(.createRecording, state: ProductAccessEvaluator.state(for: receipt)))
    }

    @Test("Receipt limits and bindings are exact")
    func exactBindingAndLimits() throws {
        #expect(throws: LicenseCoreError.bindingMismatch) {
            _ = try validator.validate(
                LicenseCoreFixtures.perpetual(),
                bindingType: .hub,
                bindingID: "mac-fixture",
                now: LicenseCoreFixtures.issued
            )
        }
        var wrongLimit = LicenseCoreFixtures.perpetual()
        wrongLimit.hubLimit = 2
        #expect(throws: LicenseCoreError.invalidLimits) {
            _ = try validator.validate(
                wrongLimit,
                bindingType: .mac,
                bindingID: "mac-fixture",
                now: LicenseCoreFixtures.issued
            )
        }
    }

    @Test("Unknown receipt literals and non-trial deny reasons fail closed")
    func statusVocabulary() throws {
        let unknownPerpetual = LicenseCoreFixtures.perpetual(
            status: LicenseReceiptStatus(rawValue: "paused"),
            denyReason: .revoked
        )
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try validator.validate(
                unknownPerpetual,
                bindingType: .mac,
                bindingID: "mac-fixture",
                now: LicenseCoreFixtures.issued
            )
        }

        var unknownAccessMode = LicenseCoreFixtures.perpetual()
        unknownAccessMode.accessMode = LicenseAccessMode(rawValue: "unexpected-mode")
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try validator.validate(
                unknownAccessMode,
                bindingType: .mac,
                bindingID: "mac-fixture",
                now: LicenseCoreFixtures.issued
            )
        }

        var managedFull = LicenseCoreFixtures.perpetual()
        managedFull.accessMode = .managedFull
        let validatedManagedFull = try validator.validate(
            managedFull,
            bindingType: .mac,
            bindingID: "mac-fixture",
            now: LicenseCoreFixtures.issued
        )
        #expect(validatedManagedFull.receipt.accessMode == .managedFull)

        var unknownTrial = LicenseCoreFixtures.trial()
        unknownTrial.status = TrialReceiptStatus(rawValue: "paused")
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try validator.validate(
                unknownTrial,
                bindingID: "mac-fixture",
                now: LicenseCoreFixtures.issued
            )
        }

        var invalidTrialDeny = LicenseCoreFixtures.trial()
        invalidTrialDeny.status = .denied
        invalidTrialDeny.denyReason = .refunded
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try validator.validate(
                invalidTrialDeny,
                bindingID: "mac-fixture",
                now: LicenseCoreFixtures.issued
            )
        }

        var wrongBindingDeny = LicenseCoreFixtures.perpetual(
            status: .denied,
            denyReason: .hubDeactivated
        )
        wrongBindingDeny.bindingKind = .mac
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try validator.validate(
                wrongBindingDeny,
                bindingType: .mac,
                bindingID: "mac-fixture",
                now: LicenseCoreFixtures.issued
            )
        }
    }

    @Test("Trial boundary is exclusive and existing data remains readable")
    func trialBoundary() throws {
        let trial = LicenseCoreFixtures.trial()
        let end = try #require(LicenseDate.parse(trial.trialEndsAt))
        let validated = try validator.validate(trial, bindingID: "mac-fixture", now: end)
        let before = ProductAccessEvaluator.state(for: validated, at: end.addingTimeInterval(-0.001))
        let atBoundary = ProductAccessEvaluator.state(for: validated, at: end)

        #expect(ProductAccessEvaluator.allows(.createRecording, state: before))
        #expect(!ProductAccessEvaluator.allows(.createRecording, state: atBoundary))
        #expect(ProductAccessEvaluator.allows(.readExistingData, state: atBoundary))
        #expect(ProductAccessEvaluator.allows(.exportExistingData, state: atBoundary))
        #expect(!ProductAccessEvaluator.allows(.uploadToHub, state: atBoundary))
        #expect(!ProductAccessEvaluator.allows(.createPublicShare, state: atBoundary))
    }

    @Test("Trial duration is exactly the signed fourteen-day policy")
    func exactTrialDuration() {
        var shortened = LicenseCoreFixtures.trial()
        shortened.trialEndsAt = LicenseDate.format(
            LicenseCoreFixtures.date(shortened.trialEndsAt).addingTimeInterval(-1)
        )
        #expect(throws: LicenseCoreError.invalidChronology) {
            _ = try validator.validate(
                shortened,
                bindingID: "mac-fixture",
                now: LicenseCoreFixtures.issued
            )
        }
    }

    @Test("Refund and revocation preserve read and export only")
    func denyReceipt() throws {
        let receipt = try validator.validate(
            LicenseCoreFixtures.perpetual(status: .denied, denyReason: .refunded),
            bindingType: .mac,
            bindingID: "mac-fixture",
            now: LicenseCoreFixtures.issued
        )
        let state = ProductAccessEvaluator.state(for: receipt)
        #expect(ProductAccessEvaluator.allows(.readExistingData, state: state))
        #expect(ProductAccessEvaluator.allows(.exportExistingData, state: state))
        #expect(!ProductAccessEvaluator.allows(.editProject, state: state))
    }
}
