import XCTest
@testable import DisplayPilot

final class DistributionProfileTests: XCTestCase {
    func testProfilesUseDistinctPersistentAndServiceNamespaces() {
        let direct = profile(.direct)
        let qa = profile(.qa)
        let internalProfile = profile(.internal)

        XCTAssertEqual(direct.bundleIdentifier, "de.vossmedien.DisplayPilot")
        XCTAssertEqual(qa.bundleIdentifier, "de.vossmedien.DisplayPilot.qa")
        XCTAssertEqual(internalProfile.bundleIdentifier, "de.vossmedien.DisplayPilot.internal")
        XCTAssertEqual(Set([direct.defaultsSuiteIdentifier, qa.defaultsSuiteIdentifier, internalProfile.defaultsSuiteIdentifier]).count, 3)
        XCTAssertEqual(Set([direct.keychainServiceIdentifier, qa.keychainServiceIdentifier, internalProfile.keychainServiceIdentifier]).count, 3)
        XCTAssertEqual(Set([direct.updateChannelIdentifier, qa.updateChannelIdentifier, internalProfile.updateChannelIdentifier]).count, 3)
        XCTAssertEqual(Set([direct.cloudKitContainerIdentifier, qa.cloudKitContainerIdentifier, internalProfile.cloudKitContainerIdentifier]).count, 3)
        XCTAssertEqual(direct.cloudKitContainerIdentifier, "iCloud.de.vossmedien.DisplayPilot")
    }

    func testPackagedFlavorAndBundleIdentifierMustMatchCompiledProfile() {
        let mismatch = DistributionProfile.resolve(
            compiledFlavor: .direct,
            bundleIdentifier: "de.vossmedien.DisplayPilot.qa",
            bundledFlavor: "qa",
            isApplicationBundle: true
        )
        XCTAssertEqual(
            mismatch.issue,
            .bundleFlavorMismatch(expected: "direct", actual: "qa")
        )
        XCTAssertFalse(mismatch.isSupported)
        XCTAssertTrue(mismatch.enforcesCommerce)

        let wrongIdentifier = DistributionProfile.resolve(
            compiledFlavor: .direct,
            bundleIdentifier: "de.vossmedien.DisplayPilot.internal",
            bundledFlavor: "direct",
            isApplicationBundle: true
        )
        XCTAssertEqual(
            wrongIdentifier.issue,
            .bundleIdentifierMismatch(
                expected: "de.vossmedien.DisplayPilot",
                actual: "de.vossmedien.DisplayPilot.internal"
            )
        )
    }

    func testAppStoreProfileRemainsExplicitlyBlocked() {
        let appStore = profile(.appStore)
        XCTAssertEqual(appStore.issue, .appStoreUnsupported)
        XCTAssertFalse(appStore.isSupported)
        XCTAssertTrue(appStore.enforcesCommerce)
    }

    func testDirectConfigurationIgnoresEveryRuntimeOverride() {
        let fixture = CommercialEntitlementTestFixture()
        let bundleValues = validBundleValues(publicKey: fixture.publicKey)
        let hostileEnvironment = [
            "DISPLAYPILOT_DISTRIBUTION_FLAVOR": "internal",
            "DISPLAYPILOT_COMMERCIAL_API_BASE_URL": "http://127.0.0.1:9999",
            "DISPLAYPILOT_DEVICE_SYNC_RELAY_BASE_URL": "http://127.0.0.1:8787",
            "DISPLAYPILOT_PURCHASE_URL": "https://attacker.example/buy",
            "DISPLAYPILOT_APPCAST_URL": "https://attacker.example/feed.xml",
            "DISPLAYPILOT_ENTITLEMENT_PUBLIC_KEY": CommercialEntitlementTestFixture().publicKey,
            "DISPLAYPILOT_ENFORCE_COMMERCE": "0"
        ]

        let configuration = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: bundleValues,
            environment: hostileEnvironment
        )

        XCTAssertEqual(configuration.flavor, .direct)
        XCTAssertEqual(configuration.apiBaseURL?.absoluteString, "https://api.displaypilot.example")
        XCTAssertEqual(configuration.deviceSyncRelayBaseURL?.absoluteString, "https://sync.displaypilot.example")
        XCTAssertEqual(configuration.deviceSyncRelayConfigurationSource, .dedicated)
        XCTAssertFalse(configuration.deviceSyncAllowsDevelopmentAccess)
        XCTAssertEqual(configuration.purchaseURL?.absoluteString, "https://displaypilot.example/buy")
        XCTAssertEqual(configuration.appcastURL?.absoluteString, "https://updates.displaypilot.example/appcast.xml")
        XCTAssertEqual(configuration.pinnedEntitlementPublicKey, fixture.publicKey)
        XCTAssertTrue(configuration.enforcesCommerce)
        XCTAssertTrue(configuration.isOperational)
        XCTAssertFalse(configuration.managedFullAccessBootstrap)
    }

    func testManagedFullAccessBootstrapMustComeFromTheSignedBundleConfiguration() {
        let fixture = CommercialEntitlementTestFixture()
        let configuration = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: validBundleValues(publicKey: fixture.publicKey),
            environment: ["DISPLAYPILOT_MANAGED_FULL_ACCESS_BOOTSTRAP": "0"],
            managedFullAccessBootstrap: true
        )

        XCTAssertTrue(configuration.isOperational)
        XCTAssertTrue(configuration.managedFullAccessBootstrap)

        let hostileRuntimeOnly = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: validBundleValues(publicKey: fixture.publicKey),
            environment: ["DISPLAYPILOT_MANAGED_FULL_ACCESS_BOOTSTRAP": "1"]
        )
        XCTAssertFalse(hostileRuntimeOnly.managedFullAccessBootstrap)
    }

    func testQAAllowsExplicitOverridesButStillRequiresPinnedSecureConfiguration() {
        let fixture = CommercialEntitlementTestFixture()
        let configuration = CommercialConfiguration.resolve(
            profile: profile(.qa),
            bundleValues: [:],
            environment: [
                "DISPLAYPILOT_COMMERCIAL_API_BASE_URL": "https://qa-api.displaypilot.example",
                "DISPLAYPILOT_DEVICE_SYNC_RELAY_BASE_URL": "https://qa-sync.displaypilot.example",
                "DISPLAYPILOT_PURCHASE_URL": "https://qa.displaypilot.example/buy",
                "DISPLAYPILOT_ENTITLEMENT_PUBLIC_KEY": fixture.publicKey
            ]
        )

        XCTAssertEqual(configuration.apiBaseURL?.host, "qa-api.displaypilot.example")
        XCTAssertEqual(configuration.deviceSyncRelayBaseURL?.host, "qa-sync.displaypilot.example")
        XCTAssertEqual(configuration.pinnedEntitlementPublicKey, fixture.publicKey)
        XCTAssertTrue(configuration.enforcesCommerce)
        XCTAssertTrue(configuration.isOperational)
    }

    func testDirectMissingOrMalformedPinnedKeyFailsClosed() {
        var values = validBundleValues(publicKey: "not-a-key")
        var configuration = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: values,
            environment: [:]
        )
        XCTAssertEqual(configuration.issue, .missingEntitlementPublicKey)

        values.removeValue(forKey: "DisplayPilotCommercialAPIBaseURL")
        configuration = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: values,
            environment: [:]
        )
        XCTAssertEqual(configuration.issue, .missingAPIEndpoint)
    }

    func testDirectV2ConfigurationDoesNotRequireLegacyStaticAppcast() {
        let fixture = CommercialEntitlementTestFixture()
        var values = validBundleValues(publicKey: fixture.publicKey)
        values.removeValue(forKey: "SUFeedURL")

        let configuration = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: values,
            environment: [:]
        )

        XCTAssertNil(configuration.appcastURL)
        XCTAssertTrue(configuration.isOperational)
    }

    func testPublicAndQAConfigurationsNeverUseCommercialAPIFallbackForDeviceSync() {
        let fixture = CommercialEntitlementTestFixture()
        var values = validBundleValues(publicKey: fixture.publicKey)
        values.removeValue(forKey: "DisplayPilotDeviceSyncRelayBaseURL")

        let direct = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: values,
            environment: [:]
        )
        let qa = CommercialConfiguration.resolve(
            profile: profile(.qa),
            bundleValues: values,
            environment: [:]
        )

        XCTAssertNil(direct.deviceSyncRelayBaseURL)
        XCTAssertEqual(direct.deviceSyncRelayConfigurationSource, .missing)
        XCTAssertNil(direct.issue)
        XCTAssertNil(qa.deviceSyncRelayBaseURL)
        XCTAssertEqual(qa.deviceSyncRelayConfigurationSource, .missing)
        XCTAssertNil(qa.issue)
    }

    func testPublicDeviceSyncRelayMustBeAValidHTTPSOrigin() throws {
        let fixture = CommercialEntitlementTestFixture()
        var values = validBundleValues(publicKey: fixture.publicKey)
        values["DisplayPilotDeviceSyncRelayBaseURL"] = "http://127.0.0.1:8780"

        let configuration = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: values,
            environment: [:]
        )

        XCTAssertEqual(configuration.deviceSyncRelayConfigurationSource, .dedicated)
        let relayURL = try XCTUnwrap(configuration.deviceSyncRelayBaseURL)
        XCTAssertThrowsError(try DeviceSyncRelayEndpointPolicy(
            baseURL: relayURL,
            allowsLocalHTTP: false
        ))
    }

    func testExplicitLocalDirectDebugAccessDoesNotRequireCommercialEndpoints() {
        let configuration = CommercialConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: [:],
            environment: [:],
            grantsLocalProductAccess: true
        )

        XCTAssertFalse(configuration.enforcesCommerce)
        XCTAssertTrue(configuration.isOperational)
    }

    func testInternalRelayFallbackIsExplicitAndDevelopmentHeaderRequiresOptIn() {
        let configuration = CommercialConfiguration.resolve(
            profile: profile(.internal),
            bundleValues: ["DisplayPilotCommercialAPIBaseURL": "https://api.displaypilot.example"],
            environment: ["DISPLAYPILOT_DEVICE_SYNC_DEVELOPMENT_ACCESS": "1"]
        )

        XCTAssertEqual(configuration.deviceSyncRelayBaseURL?.absoluteString, "https://api.displaypilot.example")
        XCTAssertEqual(configuration.deviceSyncRelayConfigurationSource, .commercialAPIFallback)
        #if DEBUG
        XCTAssertTrue(configuration.deviceSyncAllowsDevelopmentAccess)
        #else
        XCTAssertFalse(configuration.deviceSyncAllowsDevelopmentAccess)
        #endif
    }

    private func profile(_ flavor: DistributionFlavor) -> DistributionProfile {
        DistributionProfile.resolve(
            compiledFlavor: flavor,
            bundleIdentifier: nil,
            bundledFlavor: nil,
            isApplicationBundle: false
        )
    }

    private func validBundleValues(publicKey: String) -> [String: String] {
        [
            "DisplayPilotCommercialAPIBaseURL": "https://api.displaypilot.example",
            "DisplayPilotDeviceSyncRelayBaseURL": "https://sync.displaypilot.example",
            "DisplayPilotPurchaseURL": "https://displaypilot.example/buy",
            "SUFeedURL": "https://updates.displaypilot.example/appcast.xml",
            "DisplayPilotEntitlementPublicKey": publicKey
        ]
    }
}
