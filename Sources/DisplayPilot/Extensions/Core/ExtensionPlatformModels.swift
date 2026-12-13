import Foundation

struct ExtensionShortcutConflict: Equatable, Identifiable, Sendable {
    let extensionID: DisplayPilotExtensionID
    let commandID: ExtensionCommandID
    let shortcut: AppHotKey
    let conflictingOwner: String

    var id: String { "\(extensionID.rawValue).\(commandID.rawValue)" }
}

struct ExtensionPlatformPresentedError: Equatable, Sendable {
    let operation: String
    let message: String
}

extension Notification.Name {
    static let displayPilotExtensionClipboardChanged = Notification.Name("displayPilot.extensionClipboardChanged")
}
