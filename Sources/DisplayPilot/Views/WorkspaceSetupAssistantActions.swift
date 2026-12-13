import SwiftUI

extension WorkspaceSetupAssistantSection {
    var visiblePresets: [DisplayPreset] {
        DisplayPreset.visible(for: dimmingStore.displays)
    }

    var visiblePresetIDs: Set<String> {
        Set(visiblePresets.map(\.id))
    }

    var connectedInputDevices: [DisplayInputDevice] {
        inputSwitchStore.connectedDevices(for: dimmingStore.displays)
    }

    var compatibilitySummary: DiagnosticsCompatibilitySummary {
        DiagnosticsReportService.compatibilitySummary(
            displays: dimmingStore.displays,
            hardwareDevicesByID: Dictionary(uniqueKeysWithValues: hardwareStore.devices.map { ($0.displayID, $0) }),
            inputDevices: connectedInputDevices,
            ddcDiagnostics: inputSwitchStore.ddcDiagnostics
        )
    }

    var setupReadiness: WorkspaceSetupReadinessSummary {
        WorkspaceSetupReadinessSummary.evaluate(
            displays: dimmingStore.displays,
            compatibility: compatibilitySummary,
            permissionItems: permissionStore.items,
            inputDeviceCount: connectedInputDevices.count,
            workspaceProfileCount: workspaceProfileStore.profiles.count,
            windowLayoutCount: windowLayoutStore.snapshots.count
        )
    }

    var setupWizard: WorkspaceSetupWizardSummary {
        WorkspaceSetupWizardSummary.evaluate(
            readiness: setupReadiness,
            automationRuleCount: automationStore.rules.count,
            isMarkedCompleted: settingsStore.settings.setupAssistant.isCompleted
        )
    }

    var nextWizardActionTitle: String {
        switch setupWizard.currentPhase?.id {
        case .detectDisplays:
            L10n.string("setup.wizard.action.refreshDisplays", "Displays aktualisieren")
        case .permissions:
            L10n.string("setup.wizard.action.requestPermissions", "Rechte prüfen")
        case .hardwareScan:
            L10n.string("setup.wizard.action.probeHardware", "Hardware prüfen")
        case .inputRouting:
            L10n.string("setup.wizard.action.prepareInputs", "Inputs vorbereiten")
        case .workspaceProfile:
            L10n.string("setup.wizard.action.createProfile", "Profil erstellen")
        case .windowLayout:
            L10n.string("setup.wizard.action.captureWindows", "Fensterlayout speichern")
        case .automations:
            L10n.string("setup.wizard.action.addAutomations", "Vorlagen hinzufügen")
        case .ready:
            L10n.string("setup.wizard.action.markDone", "Setup abschließen")
        case .none:
            L10n.string("common.refresh", "Aktualisieren")
        }
    }

    var nextWizardActionImage: String {
        switch setupWizard.currentPhase?.id {
        case .permissions:
            "lock.open"
        case .hardwareScan:
            "waveform.path.ecg"
        case .inputRouting:
            "cable.connector"
        case .workspaceProfile:
            "plus.circle"
        case .windowLayout:
            "macwindow"
        case .automations:
            "bolt.badge.automatic"
        case .ready:
            "checkmark.seal"
        case .detectDisplays, .none:
            "arrow.clockwise"
        }
    }

    var isWizardActionDisabled: Bool {
        switch setupWizard.currentPhase?.id {
        case .hardwareScan:
            hardwareStore.isProbingDDCControls || inputSwitchStore.isProbingDDC || dimmingStore.displays.allSatisfy(\.isBuiltIn)
        case .inputRouting:
            connectedInputDevices.isEmpty
        case .workspaceProfile:
            workspaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .windowLayout:
            windowLayoutStore.isWorking
        case .automations:
            automationStore.isRunning
        default:
            false
        }
    }

    var defaultWorkspaceName: String {
        switch deviceKind {
        case .thisMac:
            return inputSwitchStore.localDeviceName
        default:
            return deviceKind.title
        }
    }

    var setupSummary: String {
        if connectedInputDevices.isEmpty {
            return L10n.string("workspace.setup.summaryNoInputs", "Layout, Helligkeit, Skalierung")
        }

        let inputSummary = L10n.plural("workspace.setup.inputCount", count: connectedInputDevices.count,
                                       zero: "Keine Inputs", one: "Ein Input", other: "%d Inputs")
        return L10n.format(
            "workspace.setup.summary",
            "%@ · Layout · Fenster optional",
            inputSummary
        )
    }

    var inputRouteSummary: String {
        let routeTitle = createsInputProfile
            ? L10n.string("workspace.setup.newInputProfile", "neues Input-Profil")
            : inputSwitchStore.profileTitle(for: inputSwitchStore.primaryRoutingProfile)
        return L10n.format(
            "workspace.setup.inputSummary",
            "Input-Route: %@ für %@.",
            routeTitle,
            connectedInputDevices.map { displayNameStore.displayName(for: $0.display) }.joined(separator: ", ")
        )
    }

    func prepareDefaults() {
        if workspaceName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            workspaceName = defaultWorkspaceName
        }
        if !visiblePresetIDs.contains(selectedPresetID) {
            selectedPresetID = DisplayPreset.extendedWorkspace.id
        }
        createsInputProfile = deviceKind != .thisMac && !connectedInputDevices.isEmpty
    }

    func refreshReadiness() {
        displayStore.refresh()
        dimmingStore.refreshDisplays()
        scalingStore.refresh(displays: dimmingStore.displays)
        hardwareStore.refresh(
            displays: dimmingStore.displays,
            scalingStore: scalingStore,
            inputSwitchStore: inputSwitchStore
        )
        permissionStore.refresh(inputSwitchStore: inputSwitchStore)
    }

    func probeHardware() {
        guard inputSwitchStore.isDDCProbeEnabled else { return }
        refreshReadiness()
        inputSwitchStore.probeDDCBridge(displays: dimmingStore.displays)
        hardwareStore.probeDDCControls(
            displays: dimmingStore.displays,
            scalingStore: scalingStore,
            inputSwitchStore: inputSwitchStore
        )
    }

    func performNextWizardAction() {
        switch setupWizard.currentPhase?.id {
        case .detectDisplays, .none:
            refreshReadiness()
        case .permissions:
            showsPermissionWizard = true
        case .hardwareScan:
            probeHardware()
        case .inputRouting:
            inputSwitchStore.addStandardDeviceProfiles()
            inputSwitchStore.persistDefaultSourceIDs(for: connectedInputDevices)
            inputSwitchStore.refreshCurrentInputs(devices: connectedInputDevices)
        case .workspaceProfile:
            createWorkspace()
        case .windowLayout:
            _ = windowLayoutStore.captureNewLayout()
        case .automations:
            automationStore.addWorkspaceAutomationTemplates()
            automationStore.addWindowSnapShortcutTemplates()
        case .ready:
            settingsStore.setSetupAssistantCompleted(true)
        }
    }

    func createWorkspace() {
        displayStore.refresh()
        dimmingStore.refreshDisplays()
        scalingStore.refresh(displays: dimmingStore.displays)

        let inputDevices = connectedInputDevices
        let routeProfile = createInputRouteIfNeeded(inputDevices: inputDevices)
        let profile = workspaceProfileStore.createProfile(
            kind: deviceKind,
            name: workspaceName,
            displayPresetID: selectedPresetID,
            inputRouteProfileID: routeProfile?.id,
            alwaysAwakeEnabled: capturesAlwaysAwake ? alwaysAwakeStore.isEnabled : nil
        )

        captureWorkspacePayload(profile: profile)
        applyWorkspaceIfRequested(profile: profile)

        if setupWizard.isOperationallyReady {
            settingsStore.setSetupAssistantCompleted(true)
        }

        hasEditedName = false
        workspaceName = defaultWorkspaceName
    }

    func createInputRouteIfNeeded(inputDevices: [DisplayInputDevice]) -> InputRoutingProfile? {
        if deviceKind == .thisMac {
            return inputSwitchStore.primaryRoutingProfile
        }

        guard createsInputProfile, !inputDevices.isEmpty else {
            return nil
        }

        let profile = inputSwitchStore.addRoutingProfile(kind: deviceKind, name: workspaceName)
        if remembersCurrentInputs {
            inputSwitchStore.rememberCurrentInputs(for: profile, devices: inputDevices)
        } else {
            inputSwitchStore.persistDefaultSourceIDs(for: inputDevices)
        }
        return profile
    }
}
