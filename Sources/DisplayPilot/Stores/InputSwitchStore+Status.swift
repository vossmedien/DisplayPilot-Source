import Foundation

extension InputSwitchStore {
    func clearStatus() {
        lastMessage = nil
        lastError = nil
        ddcLastMessage = nil
        ddcLastError = nil
    }

    func reloadFromSettings() {
        let inputSettings = settingsStore.settings.input
        let powerSettings = settingsStore.settings.power
        lgHost = inputSettings.lgHost
        lgClientKey = inputSettings.lgClientKey
        lgMACAddress = inputSettings.lgMACAddress
        lgUsesSecureWebSocket = inputSettings.lgUsesSecureWebSocket
        ultrawideUsesPhysicalPower = powerSettings.ultrawideUsesPhysicalPower
        ultrawidePhysicalPowerStrategy = powerSettings.ultrawidePhysicalPowerStrategy
        physicalPowerByDisplayID = powerSettings.physicalPowerByDisplayID
        powerStateByTargetID = powerSettings.stateByTargetID
        routingProfiles = InputRoutingProfile.normalizedProfiles(
            inputSettings.routingProfiles,
            localDeviceName: localDeviceName
        )
        if let activeRoutingProfileID,
           !routingProfiles.contains(where: { $0.id == activeRoutingProfileID }) {
            self.activeRoutingProfileID = nil
        }
        lgVolume = nil
        lgMuted = nil
        clearStatus()
    }


    func apply(_ result: InputSwitchResult) {
        if let clientKey = result.clientKey, !clientKey.isEmpty {
            lgClientKey = clientKey
            needsLGPairingRepair = false
        }

        lastMessage = result.message
        needsLGTrustRepair = false
        refreshLGTrustState()
        recordInputInfo()
    }

    func apply(_ result: DisplayPowerResult) {
        if let clientKey = result.clientKey, !clientKey.isEmpty {
            lgClientKey = clientKey
            needsLGPairingRepair = false
        }

        lastMessage = result.message
        needsLGTrustRepair = false
        refreshLGTrustState()
        recordInputInfo()
    }

    func handleInputError(_ error: Error) {
        if flagLGTrustRepairIfNeeded(error) {
            lastError = error.localizedDescription
            recordInputError()
            return
        }
        if flagLGPermissionRepairIfNeeded(error) {
            lastError = L10n.string(
                "input.lg.permissionRepair",
                "LG webOS hat die Berechtigung verweigert. Starte das Pairing neu und bestätige die Anfrage am TV."
            )
            recordInputError()
            return
        }

        lastError = error.localizedDescription
        recordInputError()
    }

    func recordInputInfo(_ message: String? = nil) {
        DiagnosticsEventStore.shared.recordInfo(
            source: "InputControl",
            message: message ?? lastMessage,
            settings: settingsStore.settings
        )
    }

    func recordInputError(_ message: String? = nil) {
        DiagnosticsEventStore.shared.recordError(
            source: "InputControl",
            message: message ?? lastError,
            settings: settingsStore.settings
        )
    }

    func recordDDCInfo(_ message: String? = nil) {
        DiagnosticsEventStore.shared.recordInfo(
            source: "DDCBridge",
            message: message ?? ddcLastMessage,
            settings: settingsStore.settings
        )
    }

    func recordDDCError(_ message: String? = nil) {
        DiagnosticsEventStore.shared.recordError(
            source: "DDCBridge",
            message: message ?? ddcLastError,
            settings: settingsStore.settings
        )
    }

    @discardableResult
    func flagLGPermissionRepairIfNeeded(_ error: Error) -> Bool {
        guard case InputSwitchError.webOSPermissionDenied = error else {
            return false
        }

        needsLGPairingRepair = true
        return true
    }

    @discardableResult
    func flagLGTrustRepairIfNeeded(_ error: Error) -> Bool {
        guard case InputSwitchError.webOSCertificateChanged = error else {
            return false
        }
        needsLGTrustRepair = true
        lgTrustState = .unavailable
        return true
    }


    func logHardwareCommandStart(_ label: String, target: String) -> UInt64 {
        let startedAt = DisplayPerformanceTimer.now()
        DisplayPilotLog.performance.info("\(label, privacy: .public) start")
        return startedAt
    }

    func logHardwareCommandComplete(_ label: String, target: String, startedAt: UInt64) {
        let elapsed = DisplayPerformanceTimer.formattedElapsedMilliseconds(since: startedAt)
        DisplayPilotLog.performance.info("\(label, privacy: .public) completed in \(elapsed, privacy: .public) ms")
    }

    func logHardwareCommandFailure(_ label: String, target: String, error: Error) {
        let redactedError = PrivacyRedactor.redactSensitiveText(
            error.localizedDescription,
            host: lgHost,
            clientKey: lgClientKey,
            macAddress: lgMACAddress
        )
        DisplayPilotLog.performance.error("\(label, privacy: .public) failed: \(redactedError, privacy: .public)")
    }

    static let lgPowerStateID = "lg-configured"
}
