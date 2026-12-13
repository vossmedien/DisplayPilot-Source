import Foundation
import LicenseCore

extension CommercialStateStore {
    func claimManagedFullAccessV2(
        deviceLabel: String = LocalDeviceIdentity.current.name
    ) async {
        await performV2(successMessage: L10n.string(
            "commercial.message.managedFullAccessActive",
            "Der verwaltete Vollzugang ist aktiv."
        )) { generation in
            let receipt = try await v2API.claimManagedFullAccess(
                installationID: installationID,
                deviceLabel: deviceLabel
            )
            try requireSessionNetworkOperationCurrent(generation)
            try persistAndApplyV2(receipt, permitsClockRecovery: true)
            guard v2ReceiptSummary?.accessMode == .managedFull else {
                throw CommercialV2APIError.invalidResponse
            }
            try requireSessionNetworkOperationCurrent(generation)
            try resolveCommercialAccessRevalidationQuarantine()
        }
    }

    func startTrialV2(email: String, deviceLabel: String) async {
        await performV2(successMessage: L10n.string("commercial.message.trialActive", "Der 14-Tage-Trial ist aktiv.")) { generation in
            let receipt = try await v2API.startTrial(
                email: email,
                installationID: installationID,
                deviceLabel: deviceLabel
            )
            try requireSessionNetworkOperationCurrent(generation)
            try persistAndApplyV2(receipt, permitsClockRecovery: true)
            try requireSessionNetworkOperationCurrent(generation)
            try resolveCommercialAccessRevalidationQuarantine()
        }
    }

    func createHubTrialActivationCodeV2() async {
        await performV2(successMessage: L10n.string(
            "commercial.message.hubTrialCodeCreated",
            "Der kurzlebige Hub-Trial-Code wurde erzeugt."
        )) { generation in
            guard case .trialActive = v2AccessState,
                  let receiptToken = try secureStore.string(for: .commercialProductReceiptV2)
            else {
                throw CommercialV2APIError.rejected(statusCode: 403, code: "active_trial_receipt_required")
            }
            let activationCode = try await v2API.createHubTrialCode(
                receiptToken: receiptToken,
                bindingID: installationID
            )
            try requireSessionNetworkOperationCurrent(generation)
            hubTrialActivationCode = activationCode
        }
    }

    func activateV2(licenseKey: String, deviceLabel: String) async {
        await performV2(successMessage: L10n.string(
            "commercial.message.licenseActiveV2",
            "Die dauerhafte Lizenz ist für diesen Mac aktiviert. Berechtigte Versionen funktionieren offline ohne Ablauf."
        )) { generation in
            let response = try await v2API.activate(
                licenseKey: licenseKey,
                installationID: installationID,
                deviceLabel: deviceLabel
            )
            try requireSessionNetworkOperationCurrent(generation)
            try secureStore.setString(licenseKey, for: .commercialLicenseKey)
            try requireSessionNetworkOperationCurrent(generation)
            try persistAndApplyV2(response.receipt, permitsClockRecovery: true)
            try requireSessionNetworkOperationCurrent(generation)
            try resolveCommercialAccessRevalidationQuarantine()
            try requireSessionNetworkOperationCurrent(generation)
            devices = response.devices
        }
    }

    func restoreV2(email: String) async {
        await performV2(successMessage: nil) { generation in
            let response = try await v2API.restore(email: email)
            try requireSessionNetworkOperationCurrent(generation)
            statusMessage = L10n.format(
                "commercial.message.restoreSent",
                "Wenn eine aktive Lizenz existiert, wurde die Nachricht an %@ gesendet.",
                response.recipient
            )
        }
    }

    func deactivateDeviceV2(_ device: CommercialDevice) async {
        await performV2(successMessage: L10n.string(
            "commercial.message.deviceDeactivated",
            "Das Gerät wurde deaktiviert."
        )) { generation in
            guard let licenseKey = try secureStore.string(for: .commercialLicenseKey) else {
                throw CommercialV2APIError.rejected(statusCode: 401, code: "license_key_missing")
            }
            let activeDevices = try await v2API.deactivateDevice(
                licenseKey: licenseKey,
                deviceID: device.id
            )
            try requireSessionNetworkOperationCurrent(generation)
            devices = activeDevices
        }
    }

    func renameDeviceV2(_ device: CommercialDevice, label: String) async {
        await performV2(successMessage: L10n.string(
            "commercial.message.deviceRenamed",
            "Der Gerätename wurde aktualisiert."
        )) { generation in
            guard let licenseKey = try secureStore.string(for: .commercialLicenseKey) else {
                throw CommercialV2APIError.rejected(statusCode: 401, code: "license_key_missing")
            }
            let normalized = label.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !normalized.isEmpty, normalized.count <= 80 else {
                throw CommercialV2APIError.rejected(statusCode: 400, code: "device_label_invalid")
            }
            let activeDevices = try await v2API.renameDevice(
                licenseKey: licenseKey,
                deviceID: device.id,
                label: normalized
            )
            try requireSessionNetworkOperationCurrent(generation)
            devices = activeDevices
        }
    }

    func refreshV2Receipt(announcesSuccess: Bool) async {
        let success = announcesSuccess
            ? L10n.string("commercial.message.statusCurrent", "Der signierte Lizenzstatus ist aktuell.")
            : nil
        await performV2(successMessage: success) { generation in
            guard let token = try secureStore.string(for: .commercialProductReceiptV2) else { return }
            let response = try await v2API.refresh(receiptToken: token, bindingID: installationID)
            try requireSessionNetworkOperationCurrent(generation)
            try persistAndApplyV2(response.receipt, permitsClockRecovery: true)
            try resolveCommercialAccessRevalidationQuarantine()
            if let code = response.error {
                try requireSessionNetworkOperationCurrent(generation)
                lastError = L10n.format(
                    "commercial.error.signedReplacement",
                    "Der Server hat einen signierten Sperrstatus geliefert: %@.",
                    code
                )
            }
            if let licenseKey = try secureStore.string(for: .commercialLicenseKey) {
                try requireSessionNetworkOperationCurrent(generation)
                let activeDevices = try await v2API.listDevices(licenseKey: licenseKey).devices
                try requireSessionNetworkOperationCurrent(generation)
                devices = activeDevices
            }
        }
    }

    func refreshReleaseCatalogV2() async {
        guard requireSessionNetworkRequest() else { return }
        guard let generation = captureSessionNetworkGeneration() else { return }
        do {
            let catalog = try await v2API.releaseCatalog()
            try requireSessionNetworkOperationCurrent(generation)
            latestReleaseCatalog = catalog
        } catch is CancellationError {
            return
        } catch {
            guard sessionNetworkOperationIsCurrent(generation) else { return }
            lastError = PrivacyRedactor.redactSensitiveText(error.localizedDescription)
        }
    }

    func requestUpdateSessionV2() async throws -> CommercialV2UpdateSessionResponse {
        guard requireSessionNetworkRequest() else {
            throw CommercialV2APIError.rejected(
                statusCode: 423,
                code: "session_security_suspended"
            )
        }
        guard let generation = captureSessionNetworkGeneration() else {
            throw CancellationError()
        }
        guard usesV2Runtime,
              case .perpetualActive = v2AccessState,
              let receiptToken = try secureStore.string(for: .commercialProductReceiptV2),
              let publicKey = configuration.pinnedEntitlementPublicKey
        else { throw CommercialV2APIError.rejected(statusCode: 403, code: "perpetual_receipt_required") }
        let response: CommercialV2UpdateSessionResponse
        do {
            response = try await v2API.updateSession(
                receiptToken: receiptToken,
                bindingID: installationID
            )
            try requireSessionNetworkOperationCurrent(generation)
        } catch CommercialV2APIError.signedDeny(let receipt, let code) {
            // An update check is a voluntary online contact and therefore must
            // accept an authenticated refund/revocation/device-denial replacement
            // instead of leaving the previous active receipt in the Keychain.
            try requireSessionNetworkOperationCurrent(generation)
            try persistAndApplyV2(receipt, permitsClockRecovery: true)
            throw CommercialV2APIError.signedDeny(receipt: receipt, code: code)
        }
        let decoded = try LicenseReceiptTokenVerifier().updateSession(
            token: response.updateSession.token,
            publicKey: publicKey
        )
        guard decoded == response.updateSession.session else {
            throw CommercialV2APIError.invalidResponse
        }
        let now = try trustedClock.now()
        let validatedSession = try ReceiptValidator().validate(
            decoded,
            bindingType: .mac,
            bindingID: installationID,
            requiredScope: .appcast,
            now: now
        )
        try requireSessionNetworkOperationCurrent(generation)
        try InstalledReleasePolicy.authorize(
            exactRelease: validatedSession,
            secureStore: secureStore
        )
        try requireSessionNetworkOperationCurrent(generation)
        return response
    }

}
