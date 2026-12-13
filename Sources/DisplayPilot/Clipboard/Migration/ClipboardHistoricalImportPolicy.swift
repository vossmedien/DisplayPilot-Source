import Foundation

struct ClipboardHistoricalImportPolicy: Sendable {
    private let privacyFilter: any ClipboardPrivacyFiltering
    private let localDevice: LocalDeviceIdentity
    private let now: @Sendable () -> Date

    init(
        localDevice: LocalDeviceIdentity,
        privacyFilter: any ClipboardPrivacyFiltering = ClipboardPrivacyFilter(),
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.localDevice = localDevice
        self.privacyFilter = privacyFilter
        self.now = now
    }

    func acceptedEntries(
        from entries: [PasteHistoryEntryDescriptor],
        settings rawSettings: ClipboardSettings,
        appliesRetention: Bool = true
    ) throws -> (entries: [PasteHistoryEntryDescriptor], rejectedCount: Int) {
        let settings = try importSettings(from: rawSettings)
        let expirationDate = appliesRetention
            ? settings.retention.expirationDate(relativeTo: now())
            : nil
        var accepted: [PasteHistoryEntryDescriptor] = []
        var rejectedCount = 0
        for entry in entries {
            guard expirationDate.map({ entry.occurredAt >= $0 }) ?? true,
                  privacyFilter.decision(for: candidate(from: entry), settings: settings) == .accept
            else {
                rejectedCount += 1
                continue
            }
            accepted.append(entry)
        }
        return (accepted, rejectedCount)
    }

    func candidate(from entry: PasteHistoryEntryDescriptor) -> ClipboardCaptureCandidate {
        ClipboardCaptureCandidate(
            representations: entry.representations,
            source: ClipboardSource(
                bundleIdentifier: entry.sourceBundleIdentifier,
                applicationName: entry.sourceApplicationName,
                deviceIdentifier: localDevice.identifier,
                deviceName: entry.sourceDeviceName ?? localDevice.name,
                confidence: .declared
            ),
            occurredAt: entry.occurredAt,
            observedAt: now(),
            pasteboardTypes: entry.pasteboardTypes
        )
    }

    func importSettings(from rawSettings: ClipboardSettings) throws -> ClipboardSettings {
        var settings = rawSettings.normalized()
        guard settings.canAccessHistory else { throw PastePinboardMigrationError.clipboardDisabled }
        settings.pausedUntil = nil
        return settings
    }
}
