import Foundation

@MainActor
extension DisplayPilotSettingsStore {
    static func hydrateSecureSettings(
        in settings: inout DisplayPilotSettings,
        secureStore: any SecureSettingsStoring
    ) {
        do {
            if let host = try secureStore.string(for: .webOSHost)?.trimmedNonEmpty {
                settings.input.lgHost = host
            }
            if let clientKey = try secureStore.string(for: .webOSClientKey)?.trimmedNonEmpty {
                settings.input.lgClientKey = clientKey
            }
            if let macAddress = try secureStore.string(for: .webOSMACAddress)?.trimmedNonEmpty {
                settings.input.lgMACAddress = macAddress
            }
        } catch {
            let detail = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
            DisplayPilotLog.settings.error("Failed to load secure settings: \(detail, privacy: .public)")
        }
    }

    func persistSecureSettingsIfNeeded() throws {
        try persistSecureValue(
            settings.input.lgHost.trimmedNonEmpty,
            previousValue: &persistedWebOSHost,
            key: .webOSHost
        )
        try persistSecureValue(
            settings.input.lgClientKey.trimmedNonEmpty,
            previousValue: &persistedWebOSClientKey,
            key: .webOSClientKey
        )
        try persistSecureValue(
            settings.input.lgMACAddress.trimmedNonEmpty,
            previousValue: &persistedWebOSMACAddress,
            key: .webOSMACAddress
        )
    }

    func removeLegacyWebOSDefaults() {
        defaults.removeObject(forKey: DefaultsKey.legacyLGClientKey)
        defaults.removeObject(forKey: DefaultsKey.legacyLGHost)
        defaults.removeObject(forKey: DefaultsKey.legacyLGMACAddress)
    }

    private func persistSecureValue(
        _ value: String?,
        previousValue: inout String?,
        key: SecureSettingKey
    ) throws {
        guard value != previousValue else { return }
        if let value {
            try secureStore.setString(value, for: key)
        } else {
            try secureStore.removeValue(for: key)
        }
        previousValue = value
    }
}

private extension String {
    var trimmedNonEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
