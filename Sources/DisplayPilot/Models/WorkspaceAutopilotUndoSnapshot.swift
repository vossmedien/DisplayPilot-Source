import Foundation

struct WorkspaceAutopilotUndoSnapshot: Sendable {
    var activeProfileID: String?
    var displayPresetID: String?
    var inputRouteProfileID: String?
    var inputSourceIDByDeviceID: [String: String]
    var scalingOptionIDByDisplayID: [String: String]
    var brightnessByDisplayID: [String: Double]
    var powerStateByDisplayID: [String: DisplayPowerCommandState]
    var alwaysAwakeEnabled: Bool
    var windowLayout: WindowLayoutSnapshot?
    var windowSwitcherScope: WorkspaceWindowSwitcherScope
    var menuBarConfiguration: MenuBarControlSettings
    var clipboardAppRules: [ClipboardAppRule]
    var presentation: PresentationPrivacySettings
    var runningBundleIdentifiers: Set<String>
    var hiddenBundleIdentifiers: Set<String>
    var automationRuleEnabledByID: [String: Bool]
    var appVolume: AppVolumeSettings? = nil

    func applicationState(bundleIdentifier: String) -> WorkspaceApplicationRuntimeState {
        guard runningBundleIdentifiers.contains(bundleIdentifier) else { return .notRunning }
        return .running(isHidden: hiddenBundleIdentifiers.contains(bundleIdentifier))
    }
}
