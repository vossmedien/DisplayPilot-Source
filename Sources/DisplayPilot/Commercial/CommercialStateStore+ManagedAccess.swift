import LicenseCore

extension CommercialStateStore {
    var isManagedFullAccessActive: Bool {
        guard v2ReceiptSummary?.accessMode == .managedFull else { return false }
        if case .perpetualActive = v2AccessState { return true }
        return false
    }

    var allowsManualEntitlementRefresh: Bool {
        configuration.managedFullAccessBootstrap || state != .trialNotStarted
    }
}
