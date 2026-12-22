import Foundation

enum DisplayPilotActionRequest: Equatable, Sendable {
    case setPresentationMode(isActive: Bool, duration: TimeInterval?)
    case togglePresentationMode
    case applyWorkspace(profileID: String)
    case showProjectWorkflow
    case showProjectAssets
    case undoWorkspace
    case applyDisplayPreset(presetID: String)
    case switchInput(profileID: String)
    case restoreWindowLayout(snapshotID: String)
    case snapFocusedWindow(WindowSnapAction)
    case showClipboardShelf
    case showSmartPaste(format: SmartPasteFormat)
    case showCleanURL
    case switchAudioOutput
    case toggleMicrophoneMute
    case showQuickPanel
    case setClipboardCapturePaused(Bool)
    case focusWindow(itemID: String)
    case selectWindowTab(groupID: String, memberID: String)
    case selectRelativeWindowTab(groupID: String, offset: Int)
    case runAutomation(ruleID: String)
    case setAlwaysAwake(Bool)
    case setAppVolume(AppVolumeAutomationCommand)
    case runExtension(extensionID: DisplayPilotExtensionID, commandID: ExtensionCommandID)
    case openClipboardCollection(collectionID: String)
    case copyClipboardSnippet(snippetID: String)
    case showWindowSwitcher
    case openSettings(SettingsSection)
    case openApplication(path: String)
    case openFile(path: String)
    case performApplicationMenuCommand(ApplicationMenuCommandTarget)
    case copyGeneratedText(text: String, title: String)
}

struct ApplicationMenuCommandTarget: Equatable, Sendable {
    var processIdentifier: Int32
    var bundleIdentifier: String
    var menuPath: [String]
}

struct DisplayPilotActionResult: Equatable, Sendable {
    var succeeded: Bool
    var message: String

    static func success(_ message: String) -> DisplayPilotActionResult {
        DisplayPilotActionResult(succeeded: true, message: message)
    }

    static func failure(_ message: String) -> DisplayPilotActionResult {
        DisplayPilotActionResult(succeeded: false, message: message)
    }
}

struct DisplayPilotActionEntitySnapshot: Identifiable, Equatable, Sendable {
    enum Kind: String, CaseIterable, Equatable, Sendable {
        case workspace
        case displayPreset
        case windowLayout
        case window
        case windowTab
        case windowTabNavigation
        case automation
        case inputProfile
        case clipboardCollection
        case clipboardSnippet
        case extensionCommand
    }

    var id: String
    var kind: Kind
    var title: String
    var subtitle: String?
    var systemImage: String
}
