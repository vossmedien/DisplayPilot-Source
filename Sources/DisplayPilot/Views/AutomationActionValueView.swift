import SwiftUI

struct AutomationActionValueView: View {
    let action: AutomationAction
    let allowsShellActions: Bool
    let displayTargets: [AutomationDisplayTarget]
    let workspaceProfiles: [WorkspaceProfile]
    let inputProfiles: [InputRoutingProfile]
    let inputTitle: (InputRoutingProfile) -> String
    let windowLayouts: [WindowLayoutSnapshot]
    let customSnapPresets: [WindowSnapPreset]
    let scaleOptions: [String: [DisplayScaleOption]]
    let displayPresets: [DisplayPreset]
    let onChange: (AutomationAction) -> Void

    var body: some View {
        actionEditor
    }

    @ViewBuilder
    private var actionEditor: some View {
        switch action {
        case .applyWorkspaceProfile(let profileID):
            AutomationWorkspaceActionPicker(profileID: profileID, profiles: workspaceProfiles) {
                onChange(.applyWorkspaceProfile(profileID: $0))
            }
        case .applyDisplayPreset(let presetID):
            AutomationDisplayPresetActionPicker(presetID: presetID, presets: displayPresets) {
                onChange(.applyDisplayPreset(presetID: $0))
            }
        case .setDisplayActive(let displayID, let isActive):
            AutomationDisplayActiveActionEditor(
                displayID: displayID,
                isActive: isActive,
                displayTargets: displayTargets
            ) { newDisplayID, newIsActive in
                onChange(.setDisplayActive(displayID: newDisplayID, isActive: newIsActive))
            }
        case .switchInput(let profileID):
            AutomationInputActionPicker(profileID: profileID, profiles: inputProfiles, inputTitle: inputTitle) {
                onChange(.switchInput(profileID: $0))
            }
        case .readCurrentInputs:
            AutomationStaticActionDetail(
                text: L10n.string(
                    "automation.action.readCurrentInputs.detail",
                    "Liest die aktuellen Monitor-Inputs für alle verbundenen inputfähigen Displays."
                )
            )
        case .setBrightness(let displayID, let value):
            AutomationBrightnessActionEditor(
                displayID: displayID,
                value: value,
                displayTargets: displayTargets
            ) { newDisplayID, newValue in
                onChange(.setBrightness(displayID: newDisplayID, value: newValue))
            }
        case .setScaling(let displayID, let optionID):
            AutomationScalingActionEditor(
                displayID: displayID,
                optionID: optionID,
                displayTargets: displayTargets,
                scaleOptions: scaleOptions
            ) { newDisplayID, newOptionID in
                onChange(.setScaling(displayID: newDisplayID, optionID: newOptionID))
            }
        case .restoreWindowLayout(let snapshotID):
            AutomationWindowLayoutActionPicker(snapshotID: snapshotID, layouts: windowLayouts) {
                onChange(.restoreWindowLayout(snapshotID: $0))
            }
        case .snapFocusedWindow(let snapAction):
            AutomationSnapWindowActionPicker(snapAction: snapAction) {
                onChange(.snapFocusedWindow($0))
            }
        case .applyWindowSnapPreset(let presetID):
            AutomationWindowSnapPresetActionPicker(presetID: presetID, presets: customSnapPresets) {
                onChange(.applyWindowSnapPreset(presetID: $0))
            }
        case .moveFocusedWindowToDisplay(let displayID):
            AutomationMoveWindowDisplayActionEditor(displayID: displayID, displayTargets: displayTargets) {
                onChange(.moveFocusedWindowToDisplay(displayID: $0))
            }
        case .undoLastWindowChange:
            AutomationStaticActionDetail(
                text: L10n.string(
                    "automation.action.undoLastWindowChange.detail",
                    "Setzt die letzte DisplayPilot-Änderung am fokussierten Fenster zurück."
                )
            )
        case .openDisplaySettings:
            AutomationStaticActionDetail(text: L10n.string("layout.openArrangement", "macOS Display-Einstellungen"))
        case .setAlwaysAwake(let isEnabled):
            AutomationActionToggle(title: L10n.string("alwaysAwake.toggle", "Mac wach halten"), isEnabled: isEnabled) {
                onChange(.setAlwaysAwake($0))
            }
        case .setFocusedBrightnessKeys(let isEnabled):
            AutomationActionToggle(title: L10n.string("brightness.cursorFocus", "Helligkeitstasten folgen Cursor-Monitor"), isEnabled: isEnabled) {
                onChange(.setFocusedBrightnessKeys($0))
            }
        case .setFocusedVolumeKeys(let isEnabled):
            AutomationActionToggle(
                title: L10n.string(
                    "volume.cursorFocus",
                    "Mac-Lautstärketasten an TV/Monitor unter dem Cursor senden"
                ),
                isEnabled: isEnabled
            ) {
                onChange(.setFocusedVolumeKeys($0))
            }
        case .setAppVolume(let command):
            AppVolumeCommandEditor(command: command) { onChange(.setAppVolume($0)) }
        case .openClipboardShelf:
            AutomationStaticActionDetail(text: L10n.string(
                "automation.action.openClipboardShelf.detail",
                "Öffnet die Zwischenablage-Schnellansicht ohne Inhalte an andere Aktionen zu übergeben."
            ))
        case .showCleanURL:
            AutomationStaticActionDetail(text: L10n.string(
                "automation.action.showCleanURL.detail",
                "Öffnet die lokale Vorschau. Die Zwischenablage wird erst nach Bestätigung ersetzt."
            ))
        case .pauseClipboardCapture(let minutes):
            Picker(
                L10n.string("automation.action.pauseClipboardCapture", "Zwischenablage pausieren"),
                selection: Binding(
                    get: { minutes },
                    set: { onChange(.pauseClipboardCapture(minutes: $0)) }
                )
            ) {
                Text(L10n.string("clipboard.pause.5min", "5 Minuten")).tag(5)
                Text(L10n.string("clipboard.pause.30min", "30 Minuten")).tag(30)
                Text(L10n.string("clipboard.pause.1hour", "1 Stunde")).tag(60)
            }
            .labelsHidden()
            .pickerStyle(.menu)
        case .resumeClipboardCapture:
            AutomationStaticActionDetail(text: L10n.string(
                "automation.action.resumeClipboardCapture.detail",
                "Beendet eine zeitgesteuerte Pause der Zwischenablage-Erfassung."
            ))
        case .runExtension(let extensionID, let commandID):
            AutomationExtensionActionPicker(extensionID: extensionID, commandID: commandID) { newExtensionID, newCommandID in
                onChange(.runExtension(extensionID: newExtensionID, commandID: newCommandID))
            }
        case .runShellScript(let command):
            AutomationCommandEditor(command: command, isEnabled: allowsShellActions) {
                onChange(.runShellScript($0))
            }
        }
    }
}

private struct AutomationExtensionActionPicker: View {
    let extensionID: String
    let commandID: String
    let onChange: @MainActor @Sendable (String, String) -> Void

    var body: some View {
        Picker(
            L10n.string("automation.action.runExtension", "Erweiterung ausführen"),
            selection: Binding(
                get: { selectionKey(extensionID: extensionID, commandID: commandID) },
                set: { value in
                    let parts = value.split(separator: "|", maxSplits: 1).map(String.init)
                    guard parts.count == 2 else { return }
                    onChange(parts[0], parts[1])
                }
            )
        ) {
            ForEach(BuiltInExtensionCatalog.descriptors) { descriptor in
                Section(descriptor.title) {
                    ForEach(descriptor.commands) { command in
                        Text(command.title).tag(selectionKey(
                            extensionID: descriptor.id.rawValue,
                            commandID: command.id.rawValue
                        ))
                    }
                }
            }
        }
        .labelsHidden()
        .pickerStyle(.menu)
    }

    private func selectionKey(extensionID: String, commandID: String) -> String {
        "\(extensionID)|\(commandID)"
    }
}
