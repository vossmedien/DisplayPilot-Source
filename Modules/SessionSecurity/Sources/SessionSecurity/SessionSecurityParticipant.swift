import Foundation

public struct SessionSecurityParticipant {
    let identifier: String
    let beginSuspension: @MainActor () -> Void
    let purge: @MainActor () -> Void
    let cleanup: @MainActor () async -> Void
    let canResume: @MainActor () async -> Bool
    let resume: @MainActor () async -> Void
    let activate: @MainActor () async -> Void

    public init(
        identifier: String,
        beginSuspension: @escaping @MainActor () -> Void,
        purge: @escaping @MainActor () -> Void = {},
        cleanup: @escaping @MainActor () async -> Void = {},
        canResume: @escaping @MainActor () async -> Bool = { true },
        resume: @escaping @MainActor () async -> Void,
        activate: @escaping @MainActor () async -> Void = {}
    ) {
        self.identifier = identifier
        self.beginSuspension = beginSuspension
        self.purge = purge
        self.cleanup = cleanup
        self.canResume = canResume
        self.resume = resume
        self.activate = activate
    }
}

public enum SessionSecurityParticipantID {
    public static let commercialNetwork = "commercial-network"
    public static let clipboardRepository = "clipboard-repository"
    public static let clipboardCapture = "clipboard-capture"
    public static let clipboardSync = "clipboard-sync"
    public static let clipboardShelf = "clipboard-shelf"
    public static let clipboardLibrary = "clipboard-library"
    public static let clipboardExpansion = "clipboard-expansion"
    public static let smartPaste = "smart-paste"
    public static let windowSwitcher = "window-switcher"
    public static let extensionRuntime = "extension-runtime"
    public static let automation = "automation"
    public static let workspaceAutopilot = "workspace-autopilot"
    public static let inputAndNetwork = "input-and-network"
    public static let displayHardware = "display-hardware"
    public static let adaptiveDisplay = "adaptive-display"
    public static let actionSurfaces = "action-surfaces"
    public static let alwaysAwake = "always-awake"
    public static let menuBarControl = "menu-bar-control"
    public static let clipboardHygiene = "clipboard-hygiene"
}
