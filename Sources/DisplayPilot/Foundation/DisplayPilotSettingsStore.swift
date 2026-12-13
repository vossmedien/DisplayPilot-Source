import Foundation

@MainActor
final class DisplayPilotSettingsStore: ObservableObject {
    static let shared: DisplayPilotSettingsStore = {
        let profile = DistributionProfile.current
        let secureStore = SecureSettingsStoreFactory.makeDefault(profile: profile)
        let configuration = CommercialConfiguration.current(profile: profile)
        let identity = InstalledReleaseIdentity.current(configuration: configuration)
        let access = InstalledReleasePolicy.initialAccess(identity: identity, secureStore: secureStore)
        return DisplayPilotSettingsStore(
            defaults: DistributionDefaultsFactory.makeDefault(profile: profile),
            secureStore: secureStore,
            persistentChangesAllowed: !configuration.enforcesCommerce || access.permitsRuntime,
            initializesFeatureSetup: true
        )
    }()

    @Published private(set) var settings: DisplayPilotSettings

    let defaults: UserDefaults
    let localDevice: LocalDeviceIdentity
    let secureStore: any SecureSettingsStoring
    let persistenceCoordinator: any SettingsPersistenceCoordinating
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    private(set) var persistentChangesAllowed: Bool
    var persistedWebOSHost: String?
    var persistedWebOSClientKey: String?
    var persistedWebOSMACAddress: String?

    init(
        defaults: UserDefaults = .standard,
        localDevice: LocalDeviceIdentity = .current,
        secureStore: any SecureSettingsStoring = SecureSettingsStoreFactory.makeDefault(),
        persistenceCoordinator: (any SettingsPersistenceCoordinating)? = nil,
        persistentChangesAllowed: Bool = true,
        initializesFeatureSetup: Bool = false
    ) {
        let resolvedLocalDevice = Self.persistedLocalDeviceIdentity(
            defaults: defaults,
            fallback: localDevice
        )
        self.defaults = defaults
        self.localDevice = resolvedLocalDevice
        self.secureStore = secureStore
        self.persistenceCoordinator = persistenceCoordinator ?? SettingsPersistenceCoordinator(defaults: defaults)
        self.persistentChangesAllowed = persistentChangesAllowed
        self.settings = Self.load(
            defaults: defaults,
            localDevice: resolvedLocalDevice,
            decoder: decoder,
            secureStore: secureStore
        )
        if initializesFeatureSetup, !Self.hasExistingFeatureSetupPreferences(defaults) {
            prepareFreshFeatureSetup()
        }
        if persistentChangesAllowed { persist() }
    }

    private static func persistedLocalDeviceIdentity(
        defaults: UserDefaults,
        fallback: LocalDeviceIdentity
    ) -> LocalDeviceIdentity {
        guard let data = defaults.data(forKey: DefaultsKey.settings),
              let decoded = try? JSONDecoder().decode(DisplayPilotSettings.self, from: data)
        else {
            return fallback
        }
        let identifier = decoded.localDeviceIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !identifier.isEmpty, identifier.count <= 256 else { return fallback }
        return LocalDeviceIdentity(identifier: identifier, name: fallback.name)
    }

    func persist() {
        guard persistentChangesAllowed else { return }
        do {
            // Non-secret settings are encoded without the Keychain-backed WebOS
            // values. Flush them first so a Keychain denial or prompt cannot
            // leave a separate helper process on a stale, more-permissive policy.
            try persistenceCoordinator.flush(settings)
        } catch {
            let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DisplayPilotLog.settings.error("Failed to persist settings: \(redactedError, privacy: .public)")
        }
        do {
            try persistSecureSettingsIfNeeded()
            removeLegacyWebOSDefaults()
        } catch {
            let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DisplayPilotLog.settings.error("Failed to persist secure settings: \(redactedError, privacy: .public)")
        }
    }

    func persistDebounced() {
        guard persistentChangesAllowed else { return }
        // Scheduling the non-secret payload must not depend on unrelated
        // Keychain availability for the same reason as the synchronous path.
        persistenceCoordinator.schedule(settings)
        do {
            try persistSecureSettingsIfNeeded()
            removeLegacyWebOSDefaults()
        } catch {
            let redactedError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DisplayPilotLog.settings.error("Failed to persist secure settings: \(redactedError, privacy: .public)")
        }
    }

    func flushPendingPersistence() {
        persist()
    }

    func setPersistentChangesAllowed(_ allowed: Bool) {
        guard persistentChangesAllowed != allowed else { return }
        persistentChangesAllowed = allowed
        if allowed {
            persist()
        } else {
            persistenceCoordinator.cancel()
        }
    }

    func mutateSettings(_ update: (inout DisplayPilotSettings) -> Void) {
        var updatedSettings = settings
        update(&updatedSettings)
        settings = updatedSettings
    }
}
