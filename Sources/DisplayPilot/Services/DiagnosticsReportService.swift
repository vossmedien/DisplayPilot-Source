import Foundation
enum DiagnosticsReportService {
    static let schemaVersion = 18
    @MainActor
    static func makeReport(
        permissions: [PermissionItem],
        displayStore: DisplayStore,
        dimmingStore: DimmingStore,
        hardwareStore: DisplayHardwareStore,
        inputSwitchStore: InputSwitchStore,
        workspaceProfileStore: WorkspaceProfileStore,
        windowLayoutStore: WindowLayoutStore,
        windowRecoveryStore: WindowRecoveryStore? = nil,
        automationStore: AutomationStore,
        settingsStore: DisplayPilotSettingsStore = .shared,
        diagnosticsEventStore: DiagnosticsEventStore = .shared,
        healthMetrics: any LocalHealthMetricsRecording = LocalHealthMetricsStore.shared,
        releaseReadinessChecker: ReleaseReadinessChecking = ReleaseReadinessService(),
        extensionPlatformStore: ExtensionPlatformStore? = nil,
        windowSwitcherKeyboardHealth: WindowSwitcherKeyboardHealth = WindowSwitcherKeyboardHealth(),
        systemHealthStore: SystemHealthStore? = nil,
        featureRuntimeObservations: [DisplayPilotFeatureID: FeatureRuntimeObservation] = [:]
    ) -> DiagnosticsReport {
        healthMetrics.increment(.diagnosticReportsGenerated)
        let settings = settingsStore.settings
        let appInfo = Bundle.main.infoDictionary ?? [:]
        let hardwareDevicesByID = Dictionary(uniqueKeysWithValues: hardwareStore.devices.map { ($0.displayID, $0) })
        let inputDevices = inputSwitchStore.connectedDevices(for: dimmingStore.displays)
        return DiagnosticsReport(
            schemaVersion: schemaVersion,
            generatedAt: ISO8601DateFormatter().string(from: Date()),
            redaction: .current,
            health: DiagnosticsHealthSummary(snapshot: healthMetrics.snapshot()),
            security: securitySummary(
                inputSwitchStore: inputSwitchStore,
                automationStore: automationStore,
                settings: settings
            ),
            app: DiagnosticsAppInfo(
                bundleIdentifier: Bundle.main.bundleIdentifier ?? "de.vossmedien.DisplayPilot",
                version: appInfo["CFBundleShortVersionString"] as? String ?? "unknown",
                build: appInfo["CFBundleVersion"] as? String ?? "unknown"
            ),
            system: DiagnosticsSystemInfo(
                osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                localeIdentifier: Locale.current.identifier
            ),
            release: releaseReadinessChecker.makeSummary(),
            permissions: permissions.map(DiagnosticsPermission.init(item:)),
            displays: diagnosticsDisplays(
                displays: dimmingStore.displays,
                hardwareDevicesByID: hardwareDevicesByID,
                settings: settings
            ),
            ddcBridge: inputSwitchStore.ddcDiagnostics.map(DiagnosticsDDCBridge.init(diagnostic:)),
            compatibility: compatibilitySummary(
                displays: dimmingStore.displays,
                hardwareDevicesByID: hardwareDevicesByID,
                inputDevices: inputDevices,
                ddcDiagnostics: inputSwitchStore.ddcDiagnostics,
                operationalContext: DiagnosticsOperationalQAContext(
                    routePlans: inputSwitchStore.routePlans(devices: inputDevices),
                    workspaceProfileCount: workspaceProfileStore.profiles.count,
                    windowLayoutSnapshotCount: windowLayoutStore.snapshots.count,
                    enabledAutomationRuleCount: automationStore.enabledRuleCount
                )
            ),
            input: redactedInputSummary(
                from: settings.input,
                activeRoutingProfileID: inputSwitchStore.activeRoutingProfileID,
                needsLGPairingRepair: inputSwitchStore.needsLGPairingRepair
            ),
            profiles: DiagnosticsProfileSummary(
                workspaceProfileCount: workspaceProfileStore.profiles.count,
                activeWorkspaceProfileID: PrivacyRedactor.redactedOptionalStableIdentifier(workspaceProfileStore.activeProfileID),
                workspaceProfiles: workspaceProfileStore.profiles.enumerated().map { index, profile in
                    DiagnosticsWorkspaceProfile(profile: profile, ordinal: index + 1)
                }
            ),
            windows: DiagnosticsWindowSummary(
                layoutSnapshotCount: windowLayoutStore.snapshots.count,
                selectedLayoutSnapshotID: PrivacyRedactor.redactedOptionalStableIdentifier(windowLayoutStore.selectedSnapshot?.id),
                restorableWindowCount: windowRecoveryStore?.restorableWindowCount ?? 0
            ),
            mediaKeys: DiagnosticsMediaKeySummary(
                focusedBrightnessKeysEnabled: dimmingStore.followsFocusedDisplayForBrightnessKeys,
                focusedVolumeKeysEnabled: inputSwitchStore.followsFocusedDisplayForVolumeKeys
            ),
            windowSwitcher: windowSwitcherSummary(
                from: settings.windowSwitcher,
                permissions: permissions,
                keyboardHealth: windowSwitcherKeyboardHealth
            ),
            automation: DiagnosticsAutomationSummary(
                rules: automationStore.rules,
                advancedModeEnabled: automationStore.advancedModeEnabled,
                selectedRuleID: automationStore.selectedRule?.id
            ),
            lastEvents: mergedLastEvents(
                history: diagnosticsEventStore.events,
                current: currentEvents(
                    permissions: permissions,
                    displayStore: displayStore,
                    inputSwitchStore: inputSwitchStore,
                    hardwareStore: hardwareStore,
                    workspaceProfileStore: workspaceProfileStore,
                    windowLayoutStore: windowLayoutStore,
                    windowRecoveryStore: windowRecoveryStore,
                    automationStore: automationStore,
                    settings: settings
                )
            ),
            extensions: extensionSummary(settings: settings, store: extensionPlatformStore),
            features: featureSummary(
                settings: settings,
                permissions: permissions,
                store: extensionPlatformStore,
                systemHealthStore: systemHealthStore,
                observations: featureRuntimeObservations
            ),
            systemHealth: systemHealthSummary(store: systemHealthStore)
        )
    }
}

extension DiagnosticsReportService {
    @MainActor
    static func systemHealthSummary(store: SystemHealthStore?) -> DiagnosticsSystemHealthSummary {
        let snapshot = store?.snapshot
        let demand = store?.activeDemand ?? []
        var names: [String] = []
        if demand.contains(.power) { names.append("power") }
        if demand.contains(.thermal) { names.append("thermal") }
        if demand.contains(.memory) { names.append("memory") }
        if demand.contains(.storage) { names.append("storage") }
        if demand.contains(.network) { names.append("network") }
        return DiagnosticsSystemHealthSummary(
            monitoringActive: !demand.isEmpty,
            activeDemand: names,
            batteryLevelPercent: snapshot?.batteryLevelPercent,
            powerSource: snapshot?.powerSource.map { $0 == .externalPower ? "external" : "battery" },
            thermalState: snapshot?.thermalState?.rawValue,
            memoryPressure: snapshot?.memoryPressure?.rawValue,
            // Exact disk capacity is useful in the visible System Health surface,
            // but must not leave the app through copyable or saved diagnostics.
            freeStorageBytes: nil,
            networkAvailable: snapshot?.networkAvailable,
            networkInterfaceClass: snapshot?.networkInterfaceClass?.rawValue
        )
    }

    @MainActor
    static func extensionSummary(
        settings: DisplayPilotSettings,
        store: ExtensionPlatformStore?
    ) -> DiagnosticsExtensionSummary {
        let descriptors = store?.descriptors ?? BuiltInExtensionCatalog.descriptors
        return DiagnosticsExtensionSummary(
            registeredCount: descriptors.count,
            enabledCount: descriptors.filter { settings.extensions.state(for: $0.id).isEnabled }.count,
            shortcutConflictCount: store?.shortcutConflicts.count ?? 0,
            protectedVaultEnabled: settings.clipboard.storesDetectedSecretsInProtectedVault,
            items: descriptors.map { descriptor in
                DiagnosticsExtensionItem(
                    id: PrivacyRedactor.redactedStableIdentifier(descriptor.id.rawValue),
                    enabled: settings.extensions.state(for: descriptor.id).isEnabled,
                    runtimeState: runtimeStateName(store?.runtimeStates[descriptor.id] ?? .inactive),
                    commandCount: descriptor.commands.count,
                    grantedCapabilities: descriptor.capabilities.map(\.rawValue).sorted()
                )
            }
        )
    }

    static func runtimeStateName(_ state: DisplayPilotExtensionRuntimeState) -> String {
        switch state {
        case .inactive: "inactive"
        case .starting: "starting"
        case .active: "active"
        case .permissionMissing: "permission-missing"
        case .failed: "failed"
        }
    }
}

extension DiagnosticsReportService {
    @MainActor
    static func securitySummary(
        inputSwitchStore: InputSwitchStore,
        automationStore: AutomationStore,
        settings: DisplayPilotSettings
    ) -> DiagnosticsSecuritySummary {
        let commands = automationStore.rules.flatMap(\.actions).compactMap { action -> AutomationCommand? in
            guard case .runShellScript(let command) = action else {
                return nil
            }
            return command
        }
        let isSandboxed = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] != nil
        return DiagnosticsSecuritySummary(
            keychainClientKeyConfigured: !settings.input.lgClientKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            webOSTrustBindingState: inputSwitchStore.lgTrustState.rawValue,
            webOSSecureTransportEnabled: settings.input.lgUsesSecureWebSocket,
            advancedCommandActionsEnabled: automationStore.advancedModeEnabled,
            structuredCommandActionCount: commands.count,
            legacyCommandReviewCount: commands.filter(\.requiresReview).count,
            appSandboxEnabled: isSandboxed,
            appSandboxReason: isSandboxed ? "enabled" : "accessibility-event-taps-and-display-control"
        )
    }
}
