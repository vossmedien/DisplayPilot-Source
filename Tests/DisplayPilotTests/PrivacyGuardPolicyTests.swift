import XCTest
@testable import DisplayPilot

final class PrivacyGuardPolicyTests: XCTestCase {
    func testSensitiveEnvironmentFileTitleIsProtectedByDefault() {
        let decision = PrivacyGuardPolicy(settings: PrivacyGuardSettings()).decision(
            for: PrivacyWindowDescriptor(
                bundleIdentifier: "com.jetbrains.PhpStorm",
                windowTitle: ".env.local — Example Project"
            )
        )

        XCTAssertEqual(decision, .protect(mode: .icon, reasonID: "sensitive-window-title"))
    }

    func testKnownPasswordManagerAndKeychainAreProtectedByDefault() {
        let policy = PrivacyGuardPolicy(settings: PrivacyGuardSettings())

        XCTAssertEqual(
            policy.decision(for: PrivacyWindowDescriptor(bundleIdentifier: "com.1password.1Password", windowTitle: "Private")),
            .protect(mode: .icon, reasonID: "known-sensitive-app")
        )
        XCTAssertEqual(
            policy.decision(for: PrivacyWindowDescriptor(bundleIdentifier: "com.apple.keychainaccess", windowTitle: "Keys")),
            .protect(mode: .icon, reasonID: "known-sensitive-app")
        )
    }

    func testHigherPriorityExplicitAllowRuleOverridesBuiltInTitleProtection() {
        let settings = PrivacyGuardSettings(customRules: [
            PrivacyWindowRule(
                id: "allow-fixture",
                name: "Allow fixture",
                priority: 100,
                bundleIdentifiers: ["com.apple.TextEdit"],
                titlePattern: #"^\.env\.example"#,
                disposition: .allow
            )
        ])
        let decision = PrivacyGuardPolicy(settings: settings).decision(
            for: PrivacyWindowDescriptor(
                bundleIdentifier: "com.apple.TextEdit",
                windowTitle: ".env.example"
            )
        )

        XCTAssertEqual(decision, .allow)
    }

    func testCustomRulePriorityIsDeterministic() {
        let settings = PrivacyGuardSettings(customRules: [
            PrivacyWindowRule(
                id: "low-allow",
                name: "Low allow",
                priority: 10,
                bundleIdentifiers: ["com.example.app"],
                disposition: .allow
            ),
            PrivacyWindowRule(
                id: "high-hide",
                name: "High hide",
                priority: 20,
                bundleIdentifiers: ["com.example.app"],
                protectionMode: .hidden
            )
        ])

        XCTAssertEqual(
            PrivacyGuardPolicy(settings: settings).decision(
                for: PrivacyWindowDescriptor(bundleIdentifier: "com.example.app", windowTitle: "Document")
            ),
            .protect(mode: .hidden, reasonID: "custom-rule:high-hide")
        )
    }

    func testInvalidRegularExpressionDoesNotAccidentallyMatch() {
        let settings = PrivacyGuardSettings(customRules: [
            PrivacyWindowRule(name: "Invalid", titlePattern: "[")
        ])

        XCTAssertEqual(
            PrivacyGuardPolicy(settings: settings).decision(
                for: PrivacyWindowDescriptor(bundleIdentifier: "com.example.app", windowTitle: "Ordinary")
            ),
            .allow
        )
    }

    func testSecureFieldAlwaysFailsClosedEvenWithAllowRule() {
        let settings = PrivacyGuardSettings(customRules: [
            PrivacyWindowRule(
                name: "Allow app",
                priority: 1_000,
                bundleIdentifiers: ["com.example.app"],
                disposition: .allow
            )
        ])

        XCTAssertEqual(
            PrivacyGuardPolicy(settings: settings).decision(
                for: PrivacyWindowDescriptor(
                    bundleIdentifier: "com.example.app",
                    windowTitle: "Login",
                    hasSecureFieldFocus: true
                )
            ),
            .protect(mode: .hidden, reasonID: "secure-field")
        )
    }

    func testPresentationModeNeutralizesEveryWindow() {
        let settings = PrivacyGuardSettings(
            isEnabled: false,
            presentation: PresentationPrivacySettings(isActive: true)
        )

        XCTAssertEqual(
            PrivacyGuardPolicy(settings: settings).decision(
                for: PrivacyWindowDescriptor(bundleIdentifier: "com.example.app", windowTitle: "Ordinary")
            ),
            .protect(mode: .icon, reasonID: "presentation-mode")
        )
    }

    func testExpiredTemporaryStateIsRemovedDuringNormalization() {
        let now = Date(timeIntervalSince1970: 10_000)
        let settings = PrivacyGuardSettings(
            temporaryOverrideUntil: now.addingTimeInterval(-1),
            presentation: PresentationPrivacySettings(
                isActive: true,
                expiresAt: now.addingTimeInterval(-1)
            )
        ).normalized(at: now)

        XCTAssertNil(settings.temporaryOverrideUntil)
        XCTAssertFalse(settings.presentation.isActive)
        XCTAssertNil(settings.presentation.expiresAt)
    }

    func testNormalizationClampsPriorityAndDeduplicatesRuleIdentifiers() {
        let settings = PrivacyGuardSettings(customRules: [
            PrivacyWindowRule(id: "same", name: "First", priority: 2_000),
            PrivacyWindowRule(id: "same", name: "Second", priority: -2_000)
        ]).normalized()

        XCTAssertEqual(settings.customRules.count, 1)
        XCTAssertEqual(settings.customRules.first?.name, "First")
        XCTAssertEqual(settings.customRules.first?.priority, 1_000)
    }

    func testLegacySettingsDecodeWithSafePrivacyDefaults() throws {
        let data = Data(#"{"schemaVersion":31,"localDeviceIdentifier":"legacy"}"#.utf8)
        let decoded = try JSONDecoder().decode(DisplayPilotSettings.self, from: data)

        XCTAssertTrue(decoded.privacyGuard.isEnabled)
        XCTAssertTrue(decoded.privacyGuard.protectsKnownSensitiveApps)
        XCTAssertTrue(decoded.privacyGuard.protectsSensitiveFileNames)
        XCTAssertFalse(decoded.privacyGuard.presentation.isActive)
    }

    func testBackupRoundTripKeepsRulesButClearsTemporaryPrivacyState() throws {
        let device = LocalDeviceIdentity(identifier: "privacy-test", name: "Privacy Test Mac")
        var settings = DisplayPilotSettings.defaults(localDevice: device)
        settings.privacyGuard.customRules = [
            PrivacyWindowRule(
                id: "persisted-rule",
                name: "Protected app",
                bundleIdentifiers: ["com.example.protected"],
                protectionMode: .hidden
            )
        ]
        settings.privacyGuard.temporaryOverrideUntil = Date().addingTimeInterval(3_600)
        settings.privacyGuard.presentation.isActive = true

        let data = try DisplayPilotBackupFileService().encodedDocument(for: settings)
        let temporaryURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("displaypilot-privacy-backup-\(UUID().uuidString).json")
        try data.write(to: temporaryURL, options: .atomic)
        defer { try? FileManager.default.removeItem(at: temporaryURL) }

        let backup = try DisplayPilotBackupFileService().importSettings(from: temporaryURL)
        let restored = settings.applyingBackup(backup, localDevice: device)

        XCTAssertEqual(restored.privacyGuard.customRules.map(\.id), ["persisted-rule"])
        XCTAssertNil(restored.privacyGuard.temporaryOverrideUntil)
        XCTAssertFalse(restored.privacyGuard.presentation.isActive)
    }
}
