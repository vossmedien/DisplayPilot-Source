import Foundation

extension DiagnosticsReportService {
    static func mergedLastEvents(
        history: [DiagnosticsEvent],
        current: [DiagnosticsEvent],
        limit: Int = 100
    ) -> [DiagnosticsEvent] {
        var events = Array(history.suffix(limit))
        var seen = Set(events.map(eventIdentity))

        for event in current where !seen.contains(eventIdentity(event)) {
            events.append(event)
            seen.insert(eventIdentity(event))
        }

        return Array(events.suffix(limit))
    }

    @MainActor
    static func currentEvents(
        permissions: [PermissionItem],
        displayStore: DisplayStore,
        inputSwitchStore: InputSwitchStore,
        hardwareStore: DisplayHardwareStore,
        workspaceProfileStore: WorkspaceProfileStore,
        windowLayoutStore: WindowLayoutStore,
        windowRecoveryStore: WindowRecoveryStore?,
        automationStore: AutomationStore,
        settings: DisplayPilotSettings
    ) -> [DiagnosticsEvent] {
        var events: [DiagnosticsEvent] = []

        append(displayStore.lastMessage, source: "DisplayControl", level: "info", settings: settings, to: &events)
        append(displayStore.lastError, source: "DisplayControl", level: "error", settings: settings, to: &events)
        append(inputSwitchStore.lastMessage, source: "InputControl", level: "info", settings: settings, to: &events)
        append(inputSwitchStore.lastError, source: "InputControl", level: "error", settings: settings, to: &events)
        append(inputSwitchStore.ddcLastMessage, source: "DDCBridge", level: "info", settings: settings, to: &events)
        append(inputSwitchStore.ddcLastError, source: "DDCBridge", level: "error", settings: settings, to: &events)
        append(hardwareStore.lastMessage, source: "Hardware", level: "info", settings: settings, to: &events)
        append(hardwareStore.lastError, source: "Hardware", level: "error", settings: settings, to: &events)
        append(workspaceProfileStore.lastMessage, source: "Workspace", level: "info", settings: settings, to: &events)
        append(workspaceProfileStore.lastError, source: "Workspace", level: "error", settings: settings, to: &events)
        append(windowLayoutStore.lastMessage, source: "WindowLayout", level: "info", settings: settings, to: &events)
        append(windowLayoutStore.lastError, source: "WindowLayout", level: "error", settings: settings, to: &events)
        append(windowRecoveryStore?.lastMessage, source: "WindowRecovery", level: "info", settings: settings, to: &events)
        append(windowRecoveryStore?.lastError, source: "WindowRecovery", level: "error", settings: settings, to: &events)
        append(automationStore.lastMessage, source: "Automation", level: "info", settings: settings, to: &events)
        if automationStore.lastError != nil {
            append(
                L10n.string(
                    "diagnostics.event.automationFailure",
                    "Eine Automation ist fehlgeschlagen; private Details verbleiben ausschließlich in der App."
                ),
                source: "Automation",
                level: "error",
                settings: settings,
                to: &events
            )
        }
        append(
            windowFocusPermissionEvent(permissions: permissions, rules: automationStore.rules),
            to: &events
        )

        return events
    }

    static func windowFocusPermissionEvent(
        permissions: [PermissionItem],
        rules: [AutomationRule]
    ) -> DiagnosticsEvent? {
        guard rules.requiresAccessibilityForWindowFocus else {
            return nil
        }

        let hasAccessibility = permissions.first { $0.kind == .accessibility }?.isGranted == true
        guard !hasAccessibility else {
            return nil
        }

        return DiagnosticsEvent(
            source: "Automation",
            level: "warning",
            message: L10n.string(
                "diagnostics.event.windowFocusAccessibilityMissing",
                "Aktive Fenster-Fokus-Automationen benötigen Bedienungshilfen-Zugriff. Erlaube DisplayPilot in Datenschutz & Sicherheit > Bedienungshilfen."
            )
        )
    }

    private static func append(
        _ message: String?,
        source: String,
        level: String,
        settings: DisplayPilotSettings,
        to events: inout [DiagnosticsEvent]
    ) {
        guard let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return
        }

        events.append(DiagnosticsEvent(
            source: source,
            level: level,
            message: PrivacyRedactor.redactSensitiveText(
                message,
                host: settings.input.lgHost,
                clientKey: settings.input.lgClientKey,
                macAddress: settings.input.lgMACAddress
            )
        ))
    }

    private static func append(
        _ event: DiagnosticsEvent?,
        to events: inout [DiagnosticsEvent]
    ) {
        guard let event else {
            return
        }

        events.append(event)
    }

    private static func eventIdentity(_ event: DiagnosticsEvent) -> String {
        "\(event.source)\u{1f}\(event.level)\u{1f}\(event.message)"
    }
}
