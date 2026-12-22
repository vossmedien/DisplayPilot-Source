import Foundation

struct DeviceSyncConfiguration: Equatable, Sendable {
    let relayBaseURL: URL?
    let relayToken: String?

    static func current(
        profile: DistributionProfile = .current,
        bundle: Bundle = .main,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> DeviceSyncConfiguration {
        let keys = ["DisplayPilotDeviceSyncRelayBaseURL", "DisplayPilotDeviceSyncRelayToken"]
        let values = Dictionary(uniqueKeysWithValues: keys.compactMap { key in
            (bundle.object(forInfoDictionaryKey: key) as? String).map { (key, $0) }
        })
        return resolve(profile: profile, bundleValues: values, environment: environment)
    }

    static func resolve(
        profile: DistributionProfile,
        bundleValues: [String: String],
        environment: [String: String]
    ) -> DeviceSyncConfiguration {
        func value(environmentKey: String, bundleKey: String) -> String? {
            if profile.allowsRuntimeOverrides, let override = trimmed(environment[environmentKey]) {
                return override
            }
            return trimmed(bundleValues[bundleKey])
        }
        return DeviceSyncConfiguration(
            relayBaseURL: value(
                environmentKey: "DISPLAYPILOT_DEVICE_SYNC_RELAY_BASE_URL",
                bundleKey: "DisplayPilotDeviceSyncRelayBaseURL"
            ).flatMap(URL.init(string:)),
            relayToken: value(
                environmentKey: "DISPLAYPILOT_DEVICE_SYNC_RELAY_TOKEN",
                bundleKey: "DisplayPilotDeviceSyncRelayToken"
            )
        )
    }

    private static func trimmed(_ value: String?) -> String? {
        let result = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        return result?.isEmpty == false ? result : nil
    }
}
