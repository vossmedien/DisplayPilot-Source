import Foundation

extension DiagnosticsReportService {
    static func encode(_ report: DiagnosticsReport) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(report)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func encodeCompatibilitySummary(_ summary: DiagnosticsCompatibilitySummary) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(summary)
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func redactedInputSummary(
        from input: InputControlSettings,
        activeRoutingProfileID: String?,
        needsLGPairingRepair: Bool
    ) -> DiagnosticsInputSummary {
        DiagnosticsInputSummary(
            lgHost: PrivacyRedactor.redactedHost(input.lgHost),
            lgClientKey: PrivacyRedactor.redactedSecret(input.lgClientKey),
            lgMACAddress: PrivacyRedactor.redactedSecret(input.lgMACAddress),
            lgUsesSecureWebSocket: input.lgUsesSecureWebSocket,
            routingProfileCount: input.routingProfiles.count,
            activeRoutingProfileID: PrivacyRedactor.redactedOptionalStableIdentifier(activeRoutingProfileID),
            needsLGPairingRepair: needsLGPairingRepair
        )
    }

    static func windowSwitcherSummary(
        from settings: WindowSwitcherSettings,
        permissions: [PermissionItem],
        keyboardHealth: WindowSwitcherKeyboardHealth = WindowSwitcherKeyboardHealth()
    ) -> DiagnosticsWindowSwitcherSummary {
        let permissionStates = Dictionary(uniqueKeysWithValues: permissions.map { ($0.kind, $0.state.rawValue) })
        let normalized = settings.normalized()

        return DiagnosticsWindowSwitcherSummary(
            isEnabled: normalized.isEnabled,
            replacesAltTab: normalized.replacesAltTab,
            terminatesAltTabAfterRegistration: normalized.terminatesAltTabAfterRegistration,
            appearanceStyle: normalized.appearanceStyle.rawValue,
            thumbnailSize: normalized.thumbnailSize.rawValue,
            actionBarMode: normalized.actionBarMode.rawValue,
            screenScope: normalized.screenScope.rawValue,
            spaceScope: normalized.spaceScope.rawValue,
            ordering: normalized.ordering.rawValue,
            shortcutCount: normalized.shortcuts.count,
            enabledShortcutCount: normalized.enabledShortcuts.count,
            shortcuts: normalized.shortcuts.map(DiagnosticsWindowSwitcherShortcut.init(shortcut:)),
            enabledActions: normalized.enabledActions.map(\.rawValue).sorted(),
            importedAltTabPreferenceKeys: normalized.importedAltTabPreferences?.importedKeys ?? [],
            inputMonitoringPermission: permissionStates[.inputMonitoring] ?? PermissionGrantState.unknown.rawValue,
            screenRecordingPermission: permissionStates[.screenRecording] ?? PermissionGrantState.unknown.rawValue,
            accessibilityPermission: permissionStates[.accessibility] ?? PermissionGrantState.unknown.rawValue,
            keyboardHealthStatus: keyboardHealth.status.rawValue,
            eventTapCreated: keyboardHealth.eventTapCreated,
            eventTapEnabled: keyboardHealth.eventTapEnabled,
            runLoopSourceAttached: keyboardHealth.runLoopSourceAttached,
            secureInputEnabled: keyboardHealth.secureInputEnabled,
            lastEventReceivedAt: keyboardHealth.lastEventReceivedAt.map(diagnosticsTimestamp),
            lastShortcutMatchAt: keyboardHealth.lastShortcutMatchAt.map(diagnosticsTimestamp),
            lastRejectedKeyCode: keyboardHealth.lastRejectedKeyCode,
            lastRejectedModifierFlags: keyboardHealth.lastRejectedModifierFlags,
            registrationError: keyboardHealth.registrationError.map { error in
                PrivacyRedactor.redactSensitiveText(error)
            }
        )
    }

    private static func diagnosticsTimestamp(_ date: Date) -> String {
        ISO8601DateFormatter().string(from: date)
    }
}
