import SwiftUI

extension SettingsView {
    @ViewBuilder
    var selectedSectionContent: some View {
        switch activeSection {
        case .general:
            FeatureSetupSettingsCard(onOpen: onOpenFeatureSetup)
            appearanceSection
            launchAtLoginSection.id(DisplayPilotFeatureID.launchAtLogin.rawValue)
            alwaysAwakeSection.id(DisplayPilotFeatureID.alwaysAwake.rawValue)
        case .permissions:
            PermissionsSettingsSection(
                permissionStore: permissionStore,
                privacyGuardStore: privacyGuardStore,
                settingsStore: settingsStore,
                launchAtLoginStore: launchAtLoginStore,
                inputSwitchStore: inputSwitchStore
            )
        case .menuBar:
            MenuBarControlSettingsSection(store: menuBarControlStore, permissionStore: permissionStore)
        case .controlCenter:
            WorkspaceSceneEverydaySection(
                profileStore: workspaceProfileStore,
                autopilotStore: workspaceAutopilotStore,
                systemHealthStore: systemHealthStore,
                onOpenScenes: { navigate(to: .workspaces) }
            )
        case .workspaces:
            WorkspaceProfileSettingsSection(
                workspaceProfileStore: workspaceProfileStore,
                displayStore: displayStore,
                dimmingStore: dimmingStore,
                scalingStore: scalingStore,
                inputSwitchStore: inputSwitchStore,
                displayNameStore: displayNameStore,
                hardwareStore: hardwareStore,
                permissionStore: permissionStore,
                windowLayoutStore: windowLayoutStore,
                windowSwitcherStore: windowSwitcherStore,
                alwaysAwakeStore: alwaysAwakeStore,
                automationStore: automationStore,
                workspaceAutopilotStore: workspaceAutopilotStore,
                menuBarControlStore: menuBarControlStore,
                settingsStore: settingsStore
            )
        case .displays:
            switchedOffDisplaysSection
            DisplayHardwareSettingsSection(
                hardwareStore: hardwareStore,
                dimmingStore: dimmingStore,
                scalingStore: scalingStore,
                inputSwitchStore: inputSwitchStore,
                settingsStore: settingsStore,
                adaptiveDisplayStore: adaptiveDisplayStore,
                isFeatureEnabled: hasDisplayControlRuntimeAccess
            )
            displayNamesSection
            if !connectedPhysicalPowerDisplays.isEmpty || selectedFeatureID == .displayPower {
                physicalPowerSection.id(DisplayPilotFeatureID.displayPower.rawValue)
            }
        case .inputs:
            inputProfileSection.id(DisplayPilotFeatureID.inputProfiles.rawValue)
            inputSettingsSection.id(DisplayPilotFeatureID.localNetworkControl.rawValue)
        case .audio:
            if let appVolumeStore = AppVolumeStore.shared {
                AppVolumeSettingsSection(store: appVolumeStore)
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: L10n.string("audio.multiOutput.title", "Gemeinsame Wiedergabe"), systemImage: "hifispeaker.2")
                Toggle(L10n.string("audio.multiOutput.enabled", "Gemeinsame Wiedergabe über mehrere Geräte verwenden"), isOn: Binding(
                    get: { settingsStore.settings.featureOverridesByID[DisplayPilotFeatureID.multiOutputAudio.rawValue] ?? true },
                    set: { settingsStore.setFeatureOverride($0, for: .multiOutputAudio) }
                ))
                .accessibilityIdentifier("multi-output-enabled")
                if hasRuntimeAccess(for: .multiOutputAudio) {
                    DisplayPopoverAudioOutputSection(store: multiOutputAudioStore)
                }
            }
            .padding(12)
            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        case .windowSwitcher:
            WindowSwitcherSettingsSection(
                settingsStore: settingsStore,
                permissionStore: permissionStore,
                windowSwitcherStore: windowSwitcherStore,
                isRuntimeAvailable: hasWindowSwitcherRuntimeAccess
            )
        case .clipboard:
            ClipboardWorkspaceSection(
                settingsStore: settingsStore,
                captureStore: clipboardCaptureStore,
                shelfStore: clipboardShelfStore,
                libraryStore: clipboardLibraryStore,
                syncStore: clipboardSyncStore,
                textExpansionCoordinator: clipboardTextExpansionCoordinator,
                permissionStore: permissionStore,
                hotKeyStore: hotKeyStore,
                automationStore: automationStore,
                sensitiveVault: clipboardShelfStore.sensitiveVault
            )
        case .extensions:
            ExtensionSettingsSection(
                store: extensionPlatformStore,
                settingsStore: settingsStore,
                permissionStore: permissionStore,
                inputSwitchStore: inputSwitchStore,
                adaptiveDisplayStore: adaptiveDisplayStore,
                privacyGuardStore: privacyGuardStore,
                systemHealthStore: systemHealthStore,
                alwaysAwakeStore: alwaysAwakeStore,
                clipboardCaptureStore: clipboardCaptureStore,
                recorderStore: extensionPlatformStore.screenRecorderController.store,
                commercialStateStore: commercialStateStore,
                openSettings: { navigate(to: $0) },
                openFeatureSettings: openFeatureSettings,
                presentation: $featureCenterPresentation
            )
        case .windows:
            WindowLayoutSettingsSection(
                windowLayoutStore: windowLayoutStore,
                windowTabGroupStore: windowTabGroupStore,
                displayStore: displayStore,
                automationStore: automationStore,
                settingsStore: settingsStore
            )
        case .automation:
            AutomationSettingsSection(
                automationStore: automationStore,
                displayStore: displayStore,
                dimmingStore: dimmingStore,
                displayNameStore: displayNameStore,
                scalingStore: scalingStore,
                workspaceProfileStore: workspaceProfileStore,
                inputSwitchStore: inputSwitchStore,
                windowLayoutStore: windowLayoutStore,
                windowSwitcherStore: windowSwitcherStore,
                alwaysAwakeStore: alwaysAwakeStore,
                hotKeyStore: hotKeyStore,
                clipboardShelfStore: clipboardShelfStore,
                clipboardURLCleanCoordinator: clipboardURLCleanCoordinator,
                settingsStore: settingsStore,
                systemHealthStore: systemHealthStore,
                commercialStateStore: commercialStateStore
            )
        case .shortcuts:
            hotKeysSection
        case .migration:
            SettingsMigrationSection(
                windowSwitcherStore: windowSwitcherStore,
                windowLayoutStore: windowLayoutStore,
                settingsStore: settingsStore,
                clipboardLibraryStore: clipboardLibraryStore,
                openClipboardSettings: { navigate(to: .clipboard) }
            )
        case .diagnostics:
            DiagnosticsReportSettingsSection(
                permissionStore: permissionStore,
                displayStore: displayStore,
                dimmingStore: dimmingStore,
                scalingStore: scalingStore,
                hardwareStore: hardwareStore,
                inputSwitchStore: inputSwitchStore,
                workspaceProfileStore: workspaceProfileStore,
                windowLayoutStore: windowLayoutStore,
                windowRecoveryStore: windowRecoveryStore,
                automationStore: automationStore,
                settingsStore: settingsStore,
                hotKeyStore: hotKeyStore,
                displayNameStore: displayNameStore,
                alwaysAwakeStore: alwaysAwakeStore,
                extensionPlatformStore: extensionPlatformStore,
                windowSwitcherStore: windowSwitcherStore,
                systemHealthStore: systemHealthStore,
                featureRuntimeObservations: {
                    FeatureRuntimeObservation.snapshot(
                        alwaysAwake: alwaysAwakeStore,
                        clipboard: clipboardCaptureStore,
                        extensions: extensionPlatformStore,
                        privacyGuard: privacyGuardStore,
                        adaptiveDisplay: adaptiveDisplayStore,
                        systemHealth: systemHealthStore
                    )
                }
            )
            ddcBridgeSection
        case .license:
            CommercialSettingsSection(
                store: commercialStateStore,
                updateProvider: updateProvider
            )
        }
    }

    private var hasDisplayControlRuntimeAccess: Bool {
        hasRuntimeAccess(for: .displayControl)
    }

    private var hasWindowSwitcherRuntimeAccess: Bool {
        hasRuntimeAccess(for: .windowSwitcher)
    }

    private func hasRuntimeAccess(for id: DisplayPilotFeatureID) -> Bool {
        guard commercialStateStore.allowsApplicationRuntime,
              commercialStateStore.allowsProductActions
        else { return false }
        return DisplayPilotFeatureCatalog.hasRuntimeAccess(
            id,
            settings: settingsStore.settings
        ) { descriptor in
            commercialStateStore.featureAccessState(for: descriptor).isAllowed
        }
    }
}
