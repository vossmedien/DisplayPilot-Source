import Foundation

@MainActor
extension ClipboardSyncStore {
    func hasOperationalAccess(using settings: ClipboardSettings? = nil) -> Bool {
        let settings = settings ?? settingsStore.settings.clipboard
        return hasOperationalAccess(for: settings.syncProvider)
    }

    func hasOperationalAccess(for provider: ClipboardSyncProvider) -> Bool {
        provider.isEnabled && featureAvailabilityProvider()
    }

    func requireOperationalAccess() throws {
        guard hasOperationalAccess() else { throw ClipboardSyncProviderSelectionError.disabled }
    }

    func requireOperationalAccess(for provider: ClipboardSyncProvider) throws {
        guard hasOperationalAccess(for: provider) else {
            throw ClipboardSyncProviderSelectionError.disabled
        }
    }
}
