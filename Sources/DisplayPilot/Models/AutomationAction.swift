import Foundation

enum AutomationAction: Codable, Equatable, Sendable {
    case applyWorkspaceProfile(profileID: String)
    case applyDisplayPreset(presetID: String)
    case setDisplayActive(displayID: String, isActive: Bool)
    case switchInput(profileID: String)
    case readCurrentInputs
    case setBrightness(displayID: String, value: Double)
    case setScaling(displayID: String, optionID: String)
    case restoreWindowLayout(snapshotID: String)
    case snapFocusedWindow(WindowSnapAction)
    case applyWindowSnapPreset(presetID: String)
    case moveFocusedWindowToDisplay(displayID: String)
    case undoLastWindowChange
    case openDisplaySettings
    case setAlwaysAwake(Bool)
    case setFocusedBrightnessKeys(Bool)
    case setFocusedVolumeKeys(Bool)
    case setAppVolume(AppVolumeAutomationCommand)
    case openClipboardShelf
    case showCleanURL
    case pauseClipboardCapture(minutes: Int)
    case resumeClipboardCapture
    case runExtension(extensionID: String, commandID: String)
    case runShellScript(AutomationCommand)
}

enum AutomationActionKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case applyWorkspaceProfile
    case applyDisplayPreset
    case setDisplayActive
    case switchInput
    case readCurrentInputs
    case setBrightness
    case setScaling
    case restoreWindowLayout
    case snapFocusedWindow
    case applyWindowSnapPreset
    case moveFocusedWindowToDisplay
    case undoLastWindowChange
    case openDisplaySettings
    case setAlwaysAwake
    case setFocusedBrightnessKeys
    case setFocusedVolumeKeys
    case setAppVolume
    case openClipboardShelf
    case showCleanURL
    case pauseClipboardCapture
    case resumeClipboardCapture
    case runExtension
    case runShellScript

    var id: String { rawValue }
}

extension AutomationAction {
    var requiredFeatureIDs: Set<DisplayPilotFeatureID> {
        switch self {
        case .applyWorkspaceProfile:
            [.workspaceAutopilot]
        case .applyDisplayPreset, .setDisplayActive, .setBrightness, .openDisplaySettings:
            [.displayControl]
        case .switchInput, .readCurrentInputs:
            [.inputProfiles]
        case .setScaling:
            [.extendedResolutions]
        case .restoreWindowLayout:
            [.windowLayouts]
        case .snapFocusedWindow, .applyWindowSnapPreset,
             .moveFocusedWindowToDisplay, .undoLastWindowChange:
            [.windowManagement]
        case .setAlwaysAwake:
            [.alwaysAwake]
        case .setFocusedBrightnessKeys:
            [.focusedBrightnessKeys]
        case .setFocusedVolumeKeys:
            [.focusedVolumeKeys]
        case .setAppVolume:
            [.appVolume]
        case .openClipboardShelf:
            [.clipboardShelf]
        case .showCleanURL:
            [.clipboardCleanURL]
        case .pauseClipboardCapture, .resumeClipboardCapture:
            [.clipboardHistory]
        case .runExtension(let extensionID, _):
            [.extensionFeature(DisplayPilotExtensionID(rawValue: extensionID))]
        case .runShellScript:
            []
        }
    }

    var requiredMutationFeatureIDs: Set<DisplayPilotFeatureID> {
        switch self {
        default:
            []
        }
    }

    var kind: AutomationActionKind {
        switch self {
        case .applyWorkspaceProfile:
            .applyWorkspaceProfile
        case .applyDisplayPreset:
            .applyDisplayPreset
        case .setDisplayActive:
            .setDisplayActive
        case .switchInput:
            .switchInput
        case .readCurrentInputs:
            .readCurrentInputs
        case .setBrightness:
            .setBrightness
        case .setScaling:
            .setScaling
        case .restoreWindowLayout:
            .restoreWindowLayout
        case .snapFocusedWindow:
            .snapFocusedWindow
        case .applyWindowSnapPreset:
            .applyWindowSnapPreset
        case .moveFocusedWindowToDisplay:
            .moveFocusedWindowToDisplay
        case .undoLastWindowChange:
            .undoLastWindowChange
        case .openDisplaySettings:
            .openDisplaySettings
        case .setAlwaysAwake:
            .setAlwaysAwake
        case .setFocusedBrightnessKeys:
            .setFocusedBrightnessKeys
        case .setFocusedVolumeKeys:
            .setFocusedVolumeKeys
        case .setAppVolume:
            .setAppVolume
        case .openClipboardShelf:
            .openClipboardShelf
        case .showCleanURL:
            .showCleanURL
        case .pauseClipboardCapture:
            .pauseClipboardCapture
        case .resumeClipboardCapture:
            .resumeClipboardCapture
        case .runExtension:
            .runExtension
        case .runShellScript:
            .runShellScript
        }
    }

    static func defaultAction(for kind: AutomationActionKind) -> AutomationAction {
        switch kind {
        case .applyWorkspaceProfile:
            .applyWorkspaceProfile(profileID: "workspace-local")
        case .applyDisplayPreset:
            .applyDisplayPreset(presetID: DisplayPreset.extendedWorkspace.id)
        case .setDisplayActive:
            .setDisplayActive(displayID: DisplayIdentity.builtIn.id, isActive: true)
        case .switchInput:
            .switchInput(profileID: InputRoutingProfile.localID)
        case .readCurrentInputs:
            .readCurrentInputs
        case .setBrightness:
            .setBrightness(displayID: DisplayIdentity.builtIn.id, value: 1.0)
        case .setScaling:
            .setScaling(displayID: DisplayIdentity.builtIn.id, optionID: "")
        case .restoreWindowLayout:
            .restoreWindowLayout(snapshotID: "")
        case .snapFocusedWindow:
            .snapFocusedWindow(.leftHalf)
        case .applyWindowSnapPreset:
            .applyWindowSnapPreset(presetID: "")
        case .moveFocusedWindowToDisplay:
            .moveFocusedWindowToDisplay(displayID: DisplayIdentity.builtIn.id)
        case .undoLastWindowChange:
            .undoLastWindowChange
        case .openDisplaySettings:
            .openDisplaySettings
        case .setAlwaysAwake:
            .setAlwaysAwake(true)
        case .setFocusedBrightnessKeys:
            .setFocusedBrightnessKeys(true)
        case .setFocusedVolumeKeys:
            .setFocusedVolumeKeys(true)
        case .setAppVolume:
            .setAppVolume(.placeholder)
        case .openClipboardShelf:
            .openClipboardShelf
        case .showCleanURL:
            .showCleanURL
        case .pauseClipboardCapture:
            .pauseClipboardCapture(minutes: 30)
        case .resumeClipboardCapture:
            .resumeClipboardCapture
        case .runExtension:
            .runExtension(
                extensionID: DisplayPilotExtensionID.colorSampler.rawValue,
                commandID: ExtensionCommandID.pickColor.rawValue
            )
        case .runShellScript:
            .runShellScript(.empty)
        }
    }

}
