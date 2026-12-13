import Foundation

@MainActor
extension ClipboardSyncStore {
    func syncLibraryChangesResolvingCloudConflict(
        using service: any ClipboardDeviceSyncing,
        generation: Int,
        provider: ClipboardSyncProvider
    ) async throws {
        for attempt in 0..<2 {
            try validateSyncOperation(generation: generation, provider: provider)
            try await service.pullRemoteChanges()
            try validateSyncOperation(generation: generation, provider: provider)
            do {
                try await publishLocalDeviceIfNeeded(
                    using: service, generation: generation, provider: provider
                )
                try validateSyncOperation(generation: generation, provider: provider)
                try await service.pushPendingChanges()
                return
            } catch ClipboardCloudSyncError.serverRecordChanged where provider == .iCloud && attempt == 0 {
                // The failed save carries the server record. Pull and merge it before one retry.
                continue
            }
        }
    }

    func publishLocalDeviceIfNeeded(
        using service: any ClipboardDeviceSyncing,
        generation: Int,
        provider: ClipboardSyncProvider
    ) async throws {
        try validateSyncOperation(generation: generation, provider: provider)
        let now = Date()
        if let lastDevicePublicationAt, now.timeIntervalSince(lastDevicePublicationAt) < 15 * 60 { return }
        try await service.publishLocalDevice(alias: settingsStore.localDevice.name, appVersion: appVersion)
        try validateSyncOperation(generation: generation, provider: provider)
        lastDevicePublicationAt = now
    }

    func refreshDeviceMembersDuringSync(generation: Int) async {
        do {
            let members = try await deviceSyncManager.members()
            try validateSyncOperation(generation: generation, provider: .displayPilotDevices)
            deviceMembers = members
        } catch {
            guard (try? validateSyncOperation(
                generation: generation,
                provider: .displayPilotDevices
            )) != nil else { return }
            errorMessage = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }
}
