import Foundation

struct DisplayPilotExtensionID: RawRepresentable, Codable, Equatable, Hashable, Identifiable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    var id: String { rawValue }
}

extension DisplayPilotExtensionID {
    static let colorSampler = DisplayPilotExtensionID(rawValue: "de.vossmedien.displaypilot.color-sampler")
    static let screenTextCapture = DisplayPilotExtensionID(rawValue: "de.vossmedien.displaypilot.screen-text-capture")
    static let screenshotClipper = DisplayPilotExtensionID(rawValue: "de.vossmedien.displaypilot.screenshot-clipper")
    static let finderCutPaste = DisplayPilotExtensionID(rawValue: "de.vossmedien.displaypilot.finder-cut-paste")
    static let screenRecorder = DisplayPilotExtensionID(rawValue: "de.vossmedien.displaypilot.screen-recorder")
}

struct ExtensionCommandID: RawRepresentable, Codable, Equatable, Hashable, Identifiable, Sendable {
    let rawValue: String

    init(rawValue: String) {
        self.rawValue = rawValue
    }

    var id: String { rawValue }
}

extension ExtensionCommandID {
    static let pickColor = ExtensionCommandID(rawValue: "pick-color")
    static let captureText = ExtensionCommandID(rawValue: "capture-text")
    static let captureTextQuick = ExtensionCommandID(rawValue: "capture-text-quick")
    static let capturePreviousTextRegion = ExtensionCommandID(rawValue: "capture-previous-text-region")
    static let captureCode = ExtensionCommandID(rawValue: "capture-code")
    static let captureScreenshot = ExtensionCommandID(rawValue: "capture-screenshot")
    static let cancelFinderCutPaste = ExtensionCommandID(rawValue: "cancel-finder-cut-paste")
    static let openRecorder = ExtensionCommandID(rawValue: "open-recorder")
    static let newRecording = ExtensionCommandID(rawValue: "new-recording")
    static let pauseOrResumeRecording = ExtensionCommandID(rawValue: "pause-or-resume-recording")
    static let stopRecording = ExtensionCommandID(rawValue: "stop-recording")
}

enum DisplayPilotExtensionCategory: String, CaseIterable, Codable, Identifiable, Sendable {
    case capture
    case clipboard
    case colorAndDesign
    case windows
    case system
    case development

    var id: String { rawValue }
}

enum DisplayPilotExtensionCapability: String, CaseIterable, Codable, Hashable, Sendable {
    case clipboardRead
    case clipboardWrite
    case clipboardHistoryWrite
    case screenCapture
    case audioCapture
    case cameraCapture
    case speechRecognition
    case inputEventMetadata
    case localAI
    case colorSampling
    case opticalCharacterRecognition
    case barcodeRecognition
    case globalHotKey
    case transientOverlay
    case automationAction
    case menuBarQuickAction
    case encryptedPersistence
    case keyboardEventInterception
    case network
}

enum DisplayPilotExtensionSurface: String, CaseIterable, Codable, Hashable, Sendable {
    case settings
    case menuBarPopover
    case transientOverlay
    case automation
}

struct DisplayPilotExtensionCommandDescriptor: Codable, Equatable, Identifiable, Sendable {
    let id: ExtensionCommandID
    let titleKey: String
    let fallbackTitle: String
    let systemImage: String
    let defaultShortcut: AppHotKey?
    let exposesQuickAction: Bool

    var title: String {
        L10n.string(titleKey, fallbackTitle)
    }
}

struct DisplayPilotExtensionDescriptor: Codable, Equatable, Identifiable, Sendable {
    let id: DisplayPilotExtensionID
    let schemaVersion: Int
    let titleKey: String
    let fallbackTitle: String
    let summaryKey: String
    let fallbackSummary: String
    let systemImage: String
    let category: DisplayPilotExtensionCategory
    let capabilities: Set<DisplayPilotExtensionCapability>
    let requiredPermissions: Set<PermissionKind>
    let surfaces: Set<DisplayPilotExtensionSurface>
    let commands: [DisplayPilotExtensionCommandDescriptor]
    let isEnabledByDefault: Bool

    var title: String { L10n.string(titleKey, fallbackTitle) }
    var summary: String { L10n.string(summaryKey, fallbackSummary) }
}

enum DisplayPilotExtensionRuntimeState: Equatable, Sendable {
    case inactive
    case starting
    case active
    case permissionMissing(Set<PermissionKind>)
    case failed(code: String)
}

enum ExtensionCommandSource: String, Codable, Sendable {
    case settings
    case menuBar
    case hotKey
    case automation
    case runtimeQA
}

struct DisplayPilotExtensionCommand: Codable, Equatable, Sendable {
    let extensionID: DisplayPilotExtensionID
    let commandID: ExtensionCommandID
    let source: ExtensionCommandSource
    let payload: [String: ExtensionValue]

    init(
        extensionID: DisplayPilotExtensionID,
        commandID: ExtensionCommandID,
        source: ExtensionCommandSource,
        payload: [String: ExtensionValue] = [:]
    ) {
        self.extensionID = extensionID
        self.commandID = commandID
        self.source = source
        self.payload = payload
    }
}

struct DisplayPilotExtensionCommandResult: Equatable, Sendable {
    var didComplete: Bool
    var output: [String: ExtensionValue]

    static let completed = DisplayPilotExtensionCommandResult(didComplete: true, output: [:])
}
