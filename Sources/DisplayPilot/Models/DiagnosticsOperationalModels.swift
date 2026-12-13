import Foundation

struct DiagnosticsOperationalQAContext: Equatable, Sendable {
    let routePlans: [InputRoutePlan]
    let workspaceProfileCount: Int
    let windowLayoutSnapshotCount: Int
    let enabledAutomationRuleCount: Int
}

struct DiagnosticsInputSummary: Codable, Equatable, Sendable {
    let lgHost: String
    let lgClientKey: String
    let lgMACAddress: String
    let lgUsesSecureWebSocket: Bool
    let routingProfileCount: Int
    let activeRoutingProfileID: String?
    let needsLGPairingRepair: Bool
}

struct DiagnosticsProfileSummary: Codable, Equatable, Sendable {
    let workspaceProfileCount: Int
    let activeWorkspaceProfileID: String?
    let workspaceProfiles: [DiagnosticsWorkspaceProfile]
}

struct DiagnosticsWorkspaceProfile: Codable, Equatable, Sendable {
    let id: String
    let name: String
    let kind: String
    let displayPresetID: String?
    let inputRouteProfileID: String?
    let powerStateCount: Int
    let alwaysAwakeEnabled: Bool?
    let windowLayoutSnapshotID: String?
}

struct DiagnosticsWindowSummary: Codable, Equatable, Sendable {
    let layoutSnapshotCount: Int
    let selectedLayoutSnapshotID: String?
    let restorableWindowCount: Int
}

struct DiagnosticsMediaKeySummary: Codable, Equatable, Sendable {
    let focusedBrightnessKeysEnabled: Bool
    let focusedVolumeKeysEnabled: Bool
}

struct DiagnosticsWindowSwitcherSummary: Codable, Equatable, Sendable {
    let isEnabled: Bool
    let replacesAltTab: Bool
    let terminatesAltTabAfterRegistration: Bool
    let appearanceStyle: String
    let thumbnailSize: String
    let actionBarMode: String
    let screenScope: String
    let spaceScope: String
    let ordering: String
    let shortcutCount: Int
    let enabledShortcutCount: Int
    let shortcuts: [DiagnosticsWindowSwitcherShortcut]
    let enabledActions: [String]
    let importedAltTabPreferenceKeys: [String]
    let inputMonitoringPermission: String
    let screenRecordingPermission: String
    let accessibilityPermission: String
    let keyboardHealthStatus: String
    let eventTapCreated: Bool
    let eventTapEnabled: Bool
    let runLoopSourceAttached: Bool
    let secureInputEnabled: Bool
    let lastEventReceivedAt: String?
    let lastShortcutMatchAt: String?
    let lastRejectedKeyCode: UInt32?
    let lastRejectedModifierFlags: UInt64?
    let registrationError: String?
}

struct DiagnosticsWindowSwitcherShortcut: Codable, Equatable, Sendable {
    let shortcut: String
    let scope: String
    let isEnabled: Bool
}

struct DiagnosticsEvent: Codable, Equatable, Sendable {
    let source: String
    let level: String
    let message: String
    let occurredAt: String?

    init(source: String, level: String, message: String, occurredAt: String? = nil) {
        self.source = source
        self.level = level
        self.message = message
        self.occurredAt = occurredAt
    }
}
