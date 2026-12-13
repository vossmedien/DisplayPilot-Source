import AppKit
import Foundation

@MainActor
extension CommercialStateStore {
    func startTrial(email: String, deviceLabel: String) async {
        guard requireSessionNetworkRequest() else { return }
        if usesV2Runtime {
            await startTrialV2(email: email, deviceLabel: deviceLabel)
            return
        }
        await perform(successMessage: L10n.string("commercial.message.trialActive", "Der Trial ist aktiv.")) { generation in
            let entitlement = try await api.startTrial(
                email: email,
                installationID: installationID,
                deviceLabel: deviceLabel
            )
            try requireSessionNetworkOperationCurrent(generation)
            try persistAndApply(entitlement, permitsClockRecovery: true)
            try requireSessionNetworkOperationCurrent(generation)
            try resolveCommercialAccessRevalidationQuarantine()
        }
    }

    func activate(licenseKey: String, deviceLabel: String) async {
        guard requireSessionNetworkRequest() else { return }
        if usesV2Runtime {
            await activateV2(licenseKey: licenseKey, deviceLabel: deviceLabel)
            return
        }
        await perform(successMessage: L10n.string("commercial.message.licenseActive", "Die Lizenz ist aktiviert.")) { generation in
            let response = try await api.activate(
                licenseKey: licenseKey,
                installationID: installationID,
                deviceLabel: deviceLabel
            )
            try requireSessionNetworkOperationCurrent(generation)
            try secureStore.setString(licenseKey, for: .commercialLicenseKey)
            try requireSessionNetworkOperationCurrent(generation)
            try persistAndApply(response.entitlement, permitsClockRecovery: true)
            try requireSessionNetworkOperationCurrent(generation)
            try resolveCommercialAccessRevalidationQuarantine()
            try requireSessionNetworkOperationCurrent(generation)
            devices = response.devices ?? []
        }
    }

    func createHubTrialActivationCode() async {
        guard requireSessionNetworkRequest() else { return }
        guard usesV2Runtime else { return }
        await createHubTrialActivationCodeV2()
    }

    func restore(email: String) async {
        guard requireSessionNetworkRequest() else { return }
        if usesV2Runtime {
            await restoreV2(email: email)
            return
        }
        await perform(successMessage: nil) { generation in
            let response = try await api.restore(email: email)
            try requireSessionNetworkOperationCurrent(generation)
            statusMessage = L10n.format(
                "commercial.message.restoreSent",
                "Wenn eine aktive Lizenz existiert, wurde die Nachricht an %@ gesendet.",
                response.recipient
            )
        }
    }

    func refreshEntitlement() async {
        guard requireSessionNetworkRequest() else { return }
        await refreshEntitlement(announcesSuccess: true)
    }

    func deactivateDevice(_ device: CommercialDevice) async {
        guard requireSessionNetworkRequest() else { return }
        if usesV2Runtime {
            await deactivateDeviceV2(device)
            return
        }
        await perform(successMessage: L10n.string(
            "commercial.message.deviceDeactivated",
            "Das Gerät wurde deaktiviert."
        )) { generation in
            guard let licenseKey = try secureStore.string(for: .commercialLicenseKey) else {
                throw CommercialAPIError.rejected(statusCode: 401, code: "license_key_missing")
            }
            let activeDevices = try await api.deactivateDevice(licenseKey: licenseKey, deviceID: device.id)
            try requireSessionNetworkOperationCurrent(generation)
            devices = activeDevices
        }
    }

    func renameDevice(_ device: CommercialDevice, label: String) async {
        guard requireSessionNetworkRequest() else { return }
        guard usesV2Runtime else { return }
        await renameDeviceV2(device, label: label)
    }

    func openPurchasePage() {
        guard requireSessionNetworkRequest() else { return }
        guard let purchaseURL = configuration.purchaseURL,
              (try? CommercialEndpointPolicy.validateExternalHTTPSURL(purchaseURL)) != nil
        else {
            lastError = L10n.string(
                "commercial.error.purchaseNotConfigured",
                "Die Kaufseite ist in diesem Build nicht sicher konfiguriert."
            )
            return
        }
        NSWorkspace.shared.open(purchaseURL)
    }

}
