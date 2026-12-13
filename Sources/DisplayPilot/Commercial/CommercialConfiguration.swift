import Foundation

enum CommercialConfigurationIssue: Error, Equatable, Sendable {
    case invalidDistributionProfile
    case missingAPIEndpoint
    case missingPurchaseURL
    case missingAppcastURL
    case missingEntitlementPublicKey
    case invalidAPIEndpoint
    case invalidPurchaseURL
    case invalidAppcastURL
}

enum DeviceSyncRelayConfigurationSource: Equatable, Sendable {
    case dedicated
    case commercialAPIFallback
    case missing
}

struct CommercialConfiguration: Sendable {
    let distributionProfile: DistributionProfile
    let apiBaseURL: URL?
    let deviceSyncRelayBaseURL: URL?
    let deviceSyncRelayConfigurationSource: DeviceSyncRelayConfigurationSource
    let deviceSyncAllowsDevelopmentAccess: Bool
    let purchaseURL: URL?
    let appcastURL: URL?
    let pinnedEntitlementPublicKey: String?
    let managedFullAccessBootstrap: Bool
    let enforcesCommerce: Bool
    let issue: CommercialConfigurationIssue?

    var flavor: DistributionFlavor { distributionProfile.flavor }
    var isOperational: Bool { issue == nil }

    init(
        distributionProfile: DistributionProfile,
        apiBaseURL: URL?,
        deviceSyncRelayBaseURL: URL? = nil,
        deviceSyncRelayConfigurationSource: DeviceSyncRelayConfigurationSource = .missing,
        deviceSyncAllowsDevelopmentAccess: Bool = false,
        purchaseURL: URL?,
        appcastURL: URL?,
        pinnedEntitlementPublicKey: String?,
        managedFullAccessBootstrap: Bool = false,
        enforcesCommerce: Bool? = nil
    ) {
        self.distributionProfile = distributionProfile
        self.apiBaseURL = apiBaseURL
        self.deviceSyncRelayBaseURL = deviceSyncRelayBaseURL
        self.deviceSyncRelayConfigurationSource = deviceSyncRelayConfigurationSource
        self.deviceSyncAllowsDevelopmentAccess = deviceSyncAllowsDevelopmentAccess
        self.purchaseURL = purchaseURL
        self.appcastURL = appcastURL
        self.pinnedEntitlementPublicKey = pinnedEntitlementPublicKey?.nilIfBlank
        self.managedFullAccessBootstrap = managedFullAccessBootstrap
        self.enforcesCommerce = enforcesCommerce ?? distributionProfile.enforcesCommerce
        self.issue = Self.validate(
            profile: distributionProfile,
            apiBaseURL: apiBaseURL,
            purchaseURL: purchaseURL,
            appcastURL: appcastURL,
            publicKey: pinnedEntitlementPublicKey?.nilIfBlank,
            enforcesCommerce: enforcesCommerce ?? distributionProfile.enforcesCommerce
        )
    }

    static func current(
        profile: DistributionProfile = .current,
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> CommercialConfiguration {
        let keys = [
            "DisplayPilotCommercialAPIBaseURL",
            "DisplayPilotDeviceSyncRelayBaseURL",
            "DisplayPilotPurchaseURL",
            "SUFeedURL",
            "DisplayPilotEntitlementPublicKey"
        ]
        let values = Dictionary(uniqueKeysWithValues: keys.compactMap { key in
            (bundle.object(forInfoDictionaryKey: key) as? String).map { (key, $0) }
        })
        #if DEBUG
        let grantsLocalProductAccess =
            bundle.object(forInfoDictionaryKey: "DisplayPilotLocalProductAccess") as? Bool == true
        let grantsDeviceSyncDevelopmentAccess =
            bundle.object(forInfoDictionaryKey: "DisplayPilotDeviceSyncDevelopmentAccess") as? Bool == true
        #else
        let grantsLocalProductAccess = false
        let grantsDeviceSyncDevelopmentAccess = false
        #endif
        let managedFullAccessBootstrap =
            bundle.object(forInfoDictionaryKey: "DisplayPilotManagedFullAccessBootstrap") as? Bool == true
        return resolve(
            profile: profile,
            bundleValues: values,
            environment: environment,
            grantsLocalProductAccess: grantsLocalProductAccess,
            grantsDeviceSyncDevelopmentAccess: grantsDeviceSyncDevelopmentAccess,
            managedFullAccessBootstrap: managedFullAccessBootstrap
        )
    }

    static func resolve(
        profile: DistributionProfile,
        bundleValues: [String: String],
        environment: [String: String],
        grantsLocalProductAccess: Bool = false,
        grantsDeviceSyncDevelopmentAccess: Bool = false,
        managedFullAccessBootstrap: Bool = false
    ) -> CommercialConfiguration {
        func value(environmentKey: String, bundleKey: String) -> String? {
            if profile.allowsRuntimeOverrides, let override = environment[environmentKey]?.nilIfBlank {
                return override
            }
            return bundleValues[bundleKey]?.nilIfBlank
        }
        let apiURL = value(
            environmentKey: "DISPLAYPILOT_COMMERCIAL_API_BASE_URL",
            bundleKey: "DisplayPilotCommercialAPIBaseURL"
        ).flatMap(URL.init(string:))
        let dedicatedRelayValue = value(
            environmentKey: "DISPLAYPILOT_DEVICE_SYNC_RELAY_BASE_URL",
            bundleKey: "DisplayPilotDeviceSyncRelayBaseURL"
        )
        let dedicatedRelayURL = dedicatedRelayValue.flatMap(URL.init(string:))
        // Legacy internal bundles may intentionally share the commercial API origin.
        // Public packaging still requires the dedicated key so a visible Device Sync
        // feature can never be shipped accidentally without an explicit relay choice.
        let allowsLegacyRelayFallback = profile.flavor == .internal
        let relayURL = dedicatedRelayValue != nil
            ? dedicatedRelayURL
            : (allowsLegacyRelayFallback ? apiURL : nil)
        let relaySource: DeviceSyncRelayConfigurationSource = dedicatedRelayValue != nil
            ? .dedicated
            : (allowsLegacyRelayFallback && apiURL != nil ? .commercialAPIFallback : .missing)
        let purchaseURL = value(
            environmentKey: "DISPLAYPILOT_PURCHASE_URL",
            bundleKey: "DisplayPilotPurchaseURL"
        ).flatMap(URL.init(string:))
        let appcastURL = value(
            environmentKey: "DISPLAYPILOT_APPCAST_URL",
            bundleKey: "SUFeedURL"
        ).flatMap(URL.init(string:))
        let publicKey = value(
            environmentKey: "DISPLAYPILOT_ENTITLEMENT_PUBLIC_KEY",
            bundleKey: "DisplayPilotEntitlementPublicKey"
        )
        let overrideCommerce = profile.allowsRuntimeOverrides
            && environment["DISPLAYPILOT_ENFORCE_COMMERCE"] == "1"
        #if DEBUG
        let enforcesCommerce = grantsLocalProductAccess ? false : profile.enforcesCommerce || overrideCommerce
        let allowsBundledDirectLocalDeviceSync = profile.flavor == .direct
            && grantsLocalProductAccess
            && grantsDeviceSyncDevelopmentAccess
        let allowsDeviceSyncDevelopmentAccess = allowsBundledDirectLocalDeviceSync
            || (profile.allowsRuntimeOverrides
                && (grantsDeviceSyncDevelopmentAccess
                    || environment["DISPLAYPILOT_DEVICE_SYNC_DEVELOPMENT_ACCESS"] == "1"))
        #else
        let enforcesCommerce = profile.enforcesCommerce || overrideCommerce
        let allowsDeviceSyncDevelopmentAccess = false
        #endif
        return CommercialConfiguration(
            distributionProfile: profile,
            apiBaseURL: apiURL,
            deviceSyncRelayBaseURL: relayURL,
            deviceSyncRelayConfigurationSource: relaySource,
            deviceSyncAllowsDevelopmentAccess: allowsDeviceSyncDevelopmentAccess,
            purchaseURL: purchaseURL,
            appcastURL: appcastURL,
            pinnedEntitlementPublicKey: publicKey,
            managedFullAccessBootstrap: managedFullAccessBootstrap,
            enforcesCommerce: enforcesCommerce
        )
    }

    private static func validate(
        profile: DistributionProfile,
        apiBaseURL: URL?,
        purchaseURL: URL?,
        appcastURL: URL?,
        publicKey: String?,
        enforcesCommerce: Bool
    ) -> CommercialConfigurationIssue? {
        guard profile.isSupported else { return .invalidDistributionProfile }
        guard enforcesCommerce else { return nil }
        guard let apiBaseURL else { return .missingAPIEndpoint }
        guard (try? CommercialEndpointPolicy(baseURL: apiBaseURL)) != nil else { return .invalidAPIEndpoint }
        guard let purchaseURL else { return .missingPurchaseURL }
        guard (try? CommercialEndpointPolicy.validateExternalHTTPSURL(purchaseURL)) != nil else {
            return .invalidPurchaseURL
        }
        guard let publicKey else { return .missingEntitlementPublicKey }
        guard (try? EntitlementTokenVerifier.publicKeyRawData(publicKey)) != nil else {
            return .missingEntitlementPublicKey
        }
        // V2 obtains the appcast path from a fresh signed update session. A bundled
        // SUFeedURL is migration metadata only, but must still be safe when present.
        if let appcastURL,
           (try? CommercialEndpointPolicy.validateExternalHTTPSURL(appcastURL)) == nil {
            return .invalidAppcastURL
        }
        return nil
    }
}

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
