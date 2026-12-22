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
    }

    func testDirectSyncConfigurationIgnoresEveryRuntimeOverride() {
        let configuration = DeviceSyncConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: [
                "DisplayPilotDeviceSyncRelayBaseURL": "https://sync.displaypilot.example",
                "DisplayPilotDeviceSyncRelayToken": "bundled-token"
            ],
            environment: [
                "DISPLAYPILOT_DEVICE_SYNC_RELAY_BASE_URL": "http://127.0.0.1:8787",
                "DISPLAYPILOT_DEVICE_SYNC_RELAY_TOKEN": "hostile-token"
            ]
        )

        XCTAssertEqual(configuration.relayBaseURL?.absoluteString, "https://sync.displaypilot.example")
        XCTAssertEqual(configuration.relayToken, "bundled-token")
    }

    func testQAAllowsExplicitSyncOverrides() {
        let configuration = DeviceSyncConfiguration.resolve(
            profile: profile(.qa),
            bundleValues: [:],
            environment: [
                "DISPLAYPILOT_DEVICE_SYNC_RELAY_BASE_URL": "https://qa-sync.displaypilot.example",
                "DISPLAYPILOT_DEVICE_SYNC_RELAY_TOKEN": "qa-token"
            ]
        )

        XCTAssertEqual(configuration.relayBaseURL?.host, "qa-sync.displaypilot.example")
        XCTAssertEqual(configuration.relayToken, "qa-token")
    }

    func testRelayHasNoFallbackAndBlankValuesStayUnconfigured() {
        let configuration = DeviceSyncConfiguration.resolve(
            profile: profile(.internal),
            bundleValues: [
                "DisplayPilotCommercialAPIBaseURL": "https://api.displaypilot.example",
                "DisplayPilotDeviceSyncRelayToken": "  "
            ],
            environment: [:]
        )

        XCTAssertNil(configuration.relayBaseURL)
        XCTAssertNil(configuration.relayToken)
    }

    func testPublicDeviceSyncRelayMustBeAValidHTTPSOrigin() throws {
        let configuration = DeviceSyncConfiguration.resolve(
            profile: profile(.direct),
            bundleValues: ["DisplayPilotDeviceSyncRelayBaseURL": "http://127.0.0.1:8780"],
            environment: [:]
        )

        let relayURL = try XCTUnwrap(configuration.relayBaseURL)
        XCTAssertThrowsError(try DeviceSyncRelayEndpointPolicy(
            baseURL: relayURL,
            allowsLocalHTTP: false
        ))
    }

    private func profile(_ flavor: DistributionFlavor) -> DistributionProfile {
        DistributionProfile.resolve(
            compiledFlavor: flavor,
            bundleIdentifier: nil,
            bundledFlavor: nil,
            isApplicationBundle: false
        )
    }
}
