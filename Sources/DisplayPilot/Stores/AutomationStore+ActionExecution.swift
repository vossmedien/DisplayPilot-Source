import Foundation

extension AutomationStore {

    func perform(_ action: AutomationAction, context: AutomationContext) throws {
        guard action.requiredFeatureIDs.allSatisfy(context.featureAccessProvider) else {
            throw AutomationError.featureUnavailable
        }
        guard action.requiredMutationFeatureIDs.allSatisfy(context.featureMutationAccessProvider) else {
            throw AutomationError.featureUnavailable
        }
        switch action {
        case .applyWorkspaceProfile(let profileID):
            try applyWorkspaceProfile(profileID, context: context)
        case .applyDisplayPreset(let presetID):
            try applyDisplayPreset(presetID, context: context)
        case .setDisplayActive(let displayID, let isActive):
            context.displayStore.setExternalDisplayKey(displayID, isActive: isActive)
        case .switchInput(let profileID):
            try switchInput(profileID, context: context)
        case .readCurrentInputs:
            try readCurrentInputs(context: context)
        case .setBrightness(let displayID, let value):
            try setBrightness(displayID: displayID, value: value, context: context)
        case .setScaling(let displayID, let optionID):
            try setScaling(displayID: displayID, optionID: optionID, context: context)
        case .restoreWindowLayout(let snapshotID):
            guard context.windowLayoutStore.restoreSnapshot(withID: snapshotID) else {
                throw AutomationError.missingWindowLayout
            }
        case .snapFocusedWindow(let action):
            guard context.windowLayoutStore.snapFocusedWindow(action) else {
                throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                    ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
            }
        case .applyWindowSnapPreset(let presetID):
            try applyWindowSnapPreset(presetID, context: context)
        case .moveFocusedWindowToDisplay(let displayID):
            guard context.windowLayoutStore.moveFocusedWindow(toDisplayID: displayID) else {
                throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                    ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
            }
        case .undoLastWindowChange:
            guard context.windowLayoutStore.undoLastFocusedWindowChange() else {
                throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                    ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
            }
        case .openDisplaySettings:
            SystemSettingsService.openDisplaySettings()
        case .setAlwaysAwake(let isEnabled):
            context.alwaysAwakeStore.setEnabled(isEnabled)
        case .setFocusedBrightnessKeys(let isEnabled):
            context.dimmingStore.followsFocusedDisplayForBrightnessKeys = isEnabled
        case .setFocusedVolumeKeys(let isEnabled):
            context.inputSwitchStore.followsFocusedDisplayForVolumeKeys = isEnabled
        case .setAppVolume(let command):
            guard AppVolumeStore.shared?.apply(command) == true else { throw AutomationError.featureUnavailable }
        case .openClipboardShelf:
            guard let clipboardShelfStore = context.clipboardShelfStore else {
                throw AutomationError.clipboardUnavailable
            }
            clipboardShelfStore.present()
        case .showCleanURL:
            guard context.clipboardURLCleanCoordinator?.presentCurrentClipboard() == true else {
                throw AutomationError.clipboardUnavailable
            }
        case .pauseClipboardCapture(let minutes):
            guard let settingsStore = context.settingsStore else {
                throw AutomationError.clipboardUnavailable
            }
            let boundedMinutes = min(max(minutes, 1), 24 * 60)
            settingsStore.updateClipboardSettings {
                $0.pausedUntil = Date().addingTimeInterval(Double(boundedMinutes) * 60)
            }
        case .resumeClipboardCapture:
            guard let settingsStore = context.settingsStore else {
                throw AutomationError.clipboardUnavailable
            }
            settingsStore.updateClipboardSettings { $0.pausedUntil = nil }
        case .runExtension(let extensionID, let commandID):
            guard let extensionCommandRunner = context.extensionCommandRunner else {
                throw AutomationError.extensionUnavailable
            }
            extensionCommandRunner.execute(
                extensionID: DisplayPilotExtensionID(rawValue: extensionID),
                commandID: ExtensionCommandID(rawValue: commandID),
                source: .automation
            )
        case .runShellScript(let command):
            try runAutomationCommand(command, context: context)
        }
    }

    private func applyWorkspaceProfile(_ profileID: String, context: AutomationContext) throws {
        guard let profile = context.workspaceProfileStore.profile(withID: profileID) else {
            throw AutomationError.missingWorkspaceProfile
        }

        guard let autopilot = context.workspaceAutopilotStore else {
            throw AutomationError.featureUnavailable
        }
        guard autopilot.start(profile) else { throw AutomationError.workspaceRequiresConfirmation }
    }

    private func applyDisplayPreset(_ presetID: String, context: AutomationContext) throws {
        guard let preset = DisplayPreset.preset(withID: presetID) else {
            throw AutomationError.missingDisplayPreset
        }

        context.displayStore.apply(preset)
    }

    private func switchInput(_ profileID: String, context: AutomationContext) throws {
        guard let profile = context.inputSwitchStore.routingProfile(withID: profileID) else {
            throw AutomationError.missingInputProfile
        }
        let inputDevices = context.inputSwitchStore.connectedDevices(for: context.dimmingStore.displays)
        guard !inputDevices.isEmpty else {
            throw AutomationError.noConnectedInputDisplays
        }

        context.inputSwitchStore.switchAll(
            to: profile,
            devices: inputDevices
        )
    }

    private func readCurrentInputs(context: AutomationContext) throws {
        let inputDevices = context.inputSwitchStore.connectedDevices(for: context.dimmingStore.displays)
        guard !inputDevices.isEmpty else {
            throw AutomationError.noConnectedInputDisplays
        }

        context.inputSwitchStore.refreshCurrentInputs(devices: inputDevices)
    }

    private func setBrightness(displayID: String, value: Double, context: AutomationContext) throws {
        guard let display = context.dimmingStore.displays.first(where: { Self.displayKeys(for: $0).contains(displayID) }) else {
            throw AutomationError.missingDisplay
        }

        context.dimmingStore.setBrightness(value, for: display.id)
    }

    func setScaling(displayID: String, optionID: String, context: AutomationContext) throws {
        guard let display = context.dimmingStore.displays.first(where: { Self.displayKeys(for: $0).contains(displayID) }) else {
            throw AutomationError.missingDisplay
        }
        guard let option = context.scalingStore.options(for: display).first(where: { $0.id == optionID }) else {
            throw AutomationError.missingScalingOption
        }

        context.scalingStore.apply(option, to: display) {
            context.refreshDisplayDependentState()
        }
    }

    private func applyWindowSnapPreset(_ presetID: String, context: AutomationContext) throws {
        guard let preset = context.windowLayoutStore.customSnapPreset(withID: presetID) else {
            throw AutomationError.missingWindowSnapPreset
        }
        guard context.windowLayoutStore.applyCustomSnapPreset(preset) else {
            throw AutomationError.actionFailed(context.windowLayoutStore.lastError
                ?? WindowRecoveryError.geometryNotApplied.localizedDescription)
        }
    }

}

enum AutomationError: LocalizedError {
    case missingWorkspaceProfile
    case missingDisplayPreset
    case missingInputProfile
    case noConnectedInputDisplays
    case missingDisplay
    case missingScalingOption
    case missingWindowLayout
    case missingWindowSnapPreset
    case advancedModeRequired
    case clipboardUnavailable
    case extensionUnavailable
    case workspaceRequiresConfirmation
    case featureUnavailable
    case actionFailed(String)

    var errorDescription: String? {
        switch self {
        case .missingWorkspaceProfile:
            L10n.string("automation.error.missingWorkspace", "Workspace-Profil nicht gefunden.")
        case .missingDisplayPreset:
            L10n.string("automation.error.missingDisplayPreset", "Display-Layout nicht gefunden.")
        case .missingInputProfile:
            L10n.string("automation.error.missingInput", "Input-Profil nicht gefunden.")
        case .noConnectedInputDisplays:
            L10n.string(
                "input.profile.noConnectedDisplays.detail",
                "Es ist aktuell kein angeschlossener Monitor mit Input-Steuerung verfügbar."
            )
        case .missingDisplay:
            L10n.string("automation.error.missingDisplay", "Display nicht gefunden.")
        case .missingScalingOption:
            L10n.string("automation.error.missingScaling", "Skalierungsoption nicht gefunden.")
        case .missingWindowLayout:
            L10n.string("automation.error.missingWindowLayout", "Fensterlayout nicht gefunden.")
        case .missingWindowSnapPreset:
            L10n.string("automation.error.missingWindowSnapPreset", "Gespeicherte Fensterposition nicht gefunden.")
        case .advancedModeRequired:
            L10n.string("automation.error.advancedMode", "Shell-Aktionen benötigen den Advanced Mode.")
        case .clipboardUnavailable:
            L10n.string("automation.error.clipboardUnavailable", "Die Zwischenablage-Funktion ist nicht verfügbar.")
        case .extensionUnavailable:
            L10n.string("automation.error.extensionUnavailable", "Die Erweiterung ist nicht verfügbar oder nicht aktiv.")
        case .workspaceRequiresConfirmation:
            L10n.string("automation.error.workspaceConfirmation", "Workspace enthält riskante App-Aktionen und benötigt eine Bestätigung in DisplayPilot.")
        case .featureUnavailable:
            L10n.string("actions.feature.unavailable", "Diese Funktion ist derzeit nicht verfügbar.")
        case .actionFailed(let message):
            message
        }
    }
}
