import Foundation

extension DiagnosticsReportService {
    static func diagnosticsDisplays(
        displays: [DimmableDisplay],
        hardwareDevicesByID: [UInt32: DisplayHardwareDevice],
        settings: DisplayPilotSettings
    ) -> [DiagnosticsDisplay] {
        var externalOrdinal = 0

        return displays.map { display in
            let externalLabelOrdinal: Int?
            if display.isBuiltIn {
                externalLabelOrdinal = nil
            } else {
                externalOrdinal += 1
                externalLabelOrdinal = externalOrdinal
            }

            return DiagnosticsDisplay(
                display: display,
                externalLabelOrdinal: externalLabelOrdinal,
                hardwareDevice: hardwareDevicesByID[display.id],
                settings: settings
            )
        }
    }
}

extension DiagnosticsPermission {
    init(item: PermissionItem) {
        self.init(
            id: item.kind.rawValue,
            title: item.kind.title,
            state: item.state.rawValue,
            technicalDetail: item.technicalDetail
        )
    }
}

extension DiagnosticsDisplay {
    init(
        display: DimmableDisplay,
        externalLabelOrdinal: Int?,
        hardwareDevice: DisplayHardwareDevice?,
        settings: DisplayPilotSettings
    ) {
        self.init(
            id: PrivacyRedactor.redactedStableIdentifier(Self.rawDisplayIdentifier(display)),
            persistentID: PrivacyRedactor.redactedStableIdentifier(display.persistentID),
            label: display.isBuiltIn ? "built-in" : "external-\(externalLabelOrdinal ?? 1)",
            isBuiltIn: display.isBuiltIn,
            frame: "\(Int(display.frame.width.rounded()))x\(Int(display.frame.height.rounded()))",
            currentMode: hardwareDevice?.currentModeTitle,
            refreshRate: hardwareDevice?.refreshRateTitle,
            scaleKind: hardwareDevice?.scaleKindTitle,
            hdr: hardwareDevice?.hdrStatusTitle,
            hdrMode: hardwareDevice?.hdrMode.rawValue,
            capabilities: (hardwareDevice?.capabilities ?? []).map { capability in
                DiagnosticsCapability(capability: capability, settings: settings)
            }
        )
    }

    private static func rawDisplayIdentifier(_ display: DimmableDisplay) -> String {
        display.persistentID ?? "display-\(display.id)"
    }
}

extension DiagnosticsWindowSwitcherShortcut {
    init(shortcut: WindowSwitcherShortcut) {
        self.init(
            shortcut: shortcut.shortcut.displayTitle,
            scope: shortcut.scope.rawValue,
            isEnabled: shortcut.isEnabled
        )
    }
}

extension DiagnosticsCapability {
    init(capability: DisplayHardwareCapability, settings: DisplayPilotSettings) {
        self.init(
            kind: capability.kind.rawValue,
            state: capability.state.rawValue,
            backend: capability.backend.rawValue,
            detail: PrivacyRedactor.redactSensitiveText(
                capability.detail,
                host: settings.input.lgHost,
                clientKey: settings.input.lgClientKey,
                macAddress: settings.input.lgMACAddress
            )
        )
    }
}

extension DiagnosticsDDCBridge {
    init(diagnostic: DDCBridgeDiagnostic) {
        self.init(
            displayID: PrivacyRedactor.redactedStableIdentifier(diagnostic.display.id),
            state: diagnostic.stateTitle,
            detail: diagnostic.detail,
            busCount: diagnostic.busCount,
            hardwareID: PrivacyRedactor.redactedStableIdentifier(diagnostic.hardwareID)
        )
    }
}

extension DiagnosticsWorkspaceProfile {
    init(profile: WorkspaceProfile, ordinal: Int) {
        self.init(
            id: PrivacyRedactor.redactedStableIdentifier(profile.id),
            name: "workspace-\(ordinal)",
            kind: profile.deviceKind.rawValue,
            displayPresetID: PrivacyRedactor.redactedOptionalStableIdentifier(profile.displayPresetID),
            inputRouteProfileID: PrivacyRedactor.redactedOptionalStableIdentifier(profile.inputRouteProfileID),
            powerStateCount: profile.powerStateByDisplayID.count,
            alwaysAwakeEnabled: profile.alwaysAwakeEnabled,
            windowLayoutSnapshotID: PrivacyRedactor.redactedOptionalStableIdentifier(profile.windowLayoutSnapshotID)
        )
    }
}
