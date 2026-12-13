import Foundation

struct ClipboardMCPAccessPolicy: Sendable {
    private let readSettingsData: @Sendable () -> Data?

    init(domainIdentifier: String = DistributionProfile.current.defaultsSuiteIdentifier) {
        readSettingsData = {
            UserDefaults(suiteName: domainIdentifier)?.data(forKey: DefaultsKey.settings)
        }
    }

    init(defaults: UserDefaults) {
        let reader = ClipboardMCPDefaultsReader(defaults: defaults)
        readSettingsData = { reader.settingsData() }
    }

    @MainActor
    func isAllowed(
        featureAccessProvider: @MainActor (DisplayPilotFeatureDescriptor) -> Bool = { _ in true }
    ) -> Bool {
        guard let data = readSettingsData(),
              let settings = try? JSONDecoder().decode(DisplayPilotSettings.self, from: data) else {
            return false
        }
        return DisplayPilotFeatureCatalog.hasRuntimeAccess(
            .clipboardMCP,
            settings: settings,
            featureAccessProvider: featureAccessProvider
        )
    }
}

private final class ClipboardMCPDefaultsReader: @unchecked Sendable {
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func settingsData() -> Data? {
        defaults.data(forKey: DefaultsKey.settings)
    }
}
