import Foundation
import XCTest
@testable import DisplayPilot

final class ClipboardPEMDetectionTests: XCTestCase {
    func testRecognizesSensitiveHeadersInsideTextWithoutReadingAnyKeyMaterial() {
        let detector = ClipboardSecretDetector()
        for label in [
            "PRIVATE KEY", "RSA PRIVATE KEY", "EC PRIVATE KEY", "OPENSSH PRIVATE KEY",
            "ENCRYPTED PRIVATE KEY", "DSA PRIVATE KEY"
        ] {
            let header = "-----BEGIN \(label)-----"
            XCTAssertTrue(detector.containsLikelySecret(in: "text\n\(header)\n"))
            XCTAssertTrue(detector.containsLikelySecret(in: header.lowercased()))
        }
        XCTAssertFalse(detector.containsLikelySecret(in: "ordinary note"))
    }

    func testMiddleAndWindowBoundaryCannotHidePrivateHeaders() {
        let detector = ClipboardSecretDetector()
        let label = "RSA PRIVATE KEY"
        let marker = "-----BEGIN \(label)-----"
        let ordinary = String(repeating: "Notiz ☕️ ", count: 10_000)
        XCTAssertTrue(detector.containsLikelySecret(in: ordinary + marker + ordinary))
        let prefix = String(repeating: "a", count: 128 * 1_024 - 8)
        XCTAssertTrue(detector.containsLikelySecret(in: prefix + marker + ordinary))
        XCTAssertFalse(detector.containsLikelySecret(in: ordinary + ordinary))
    }

    func testQuotedFieldIsRejectedOrRoutedToTheOptedInVault() {
        let filter = ClipboardPrivacyFilter()
        var settings = ClipboardSettings(isEnabled: true, hasAcceptedPrivacyDisclosure: true)
        let field = "password"
        let text = #"{"\#(field)": "ordinary-example"}"#
        let now = Date()
        let candidate = ClipboardCaptureCandidate(
            representations: [ClipboardRepresentation(
                typeIdentifier: "public.utf8-plain-text", kind: .plainText, data: Data(text.utf8)
            )],
            source: ClipboardSource(
                bundleIdentifier: "com.example.editor", applicationName: "Editor", deviceIdentifier: "example",
                workspaceIdentifier: nil, projectIdentifier: nil, confidence: .inferred
            ),
            occurredAt: now, observedAt: now, pasteboardTypes: ["public.utf8-plain-text"]
        )
        settings.storesDetectedSecretsInProtectedVault = false
        XCTAssertEqual(filter.decision(for: candidate, settings: settings), .reject(.confidential))
        settings.storesDetectedSecretsInProtectedVault = true
        XCTAssertEqual(filter.decision(for: candidate, settings: settings), .protectDetectedSecret)
        XCTAssertFalse(ClipboardSecretDetector().containsLikelySecret(in: #"{"name":"password"}"#))
    }

    func testLongTokensAndLinksKeepTheirOriginalBoundaries() {
        let detector = ClipboardSecretDetector()
        let padding = String(repeating: " ", count: 129_900)
        let longPart = String(repeating: "a", count: 1_200)
        let header = "eyJ" + String(repeating: "b", count: 33)
        let signature = String(repeating: "c", count: 43)
        XCTAssertTrue(detector.containsLikelySecret(in: padding + [header, longPart, signature].joined(separator: ".")))
        let number = ["4111", "1111", "1111", "1111"]
        let link = "https://example.invalid/" + longPart + "?card=" + number.joined(separator: "%20")
        XCTAssertTrue(detector.containsLikelySecret(in: padding + link))
        let identifier = String(repeating: ".", count: 131_056) + number.joined() + "x"
        XCTAssertFalse(detector.containsLikelySecret(in: identifier))
    }

    func testPrefixedLabelsAndInputLimit() {
        let detector = ClipboardSecretDetector()
        let name = "EXAMPLE_API_KEY"
        XCTAssertFalse(detector.containsLikelySecret(in: name))
        XCTAssertTrue(detector.containsLikelySecret(in: name + "=ordinary-example"))
        let oversized = String(repeating: "a", count: ClipboardSettings.maximumAllowedTextBytes + 1)
        XCTAssertTrue(detector.containsLikelySecret(in: oversized))
    }
}
