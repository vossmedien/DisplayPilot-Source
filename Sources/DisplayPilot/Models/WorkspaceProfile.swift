import Foundation

struct WorkspaceProfile: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var systemImage: String
    var deviceKind: WorkspaceProfileDeviceKind
    var displayPresetID: String?
    var inputRouteProfileID: String?
    var scalingOptionIDByDisplayID: [String: String]
    var brightnessByDisplayID: [String: Double]
    var powerStateByDisplayID: [String: DisplayPowerCommandState]
    var alwaysAwakeEnabled: Bool?
    var windowLayoutSnapshotID: String?
    var windowSwitcherScope: WorkspaceWindowSwitcherScope?
    var automationRuleIDs: [String]
    var scene: WorkspaceSceneSettings
    var isProtected: Bool

    init(
        id: String = UUID().uuidString,
        name: String,
        systemImage: String = "rectangle.connected.to.line.below",
        deviceKind: WorkspaceProfileDeviceKind = .computer,
        displayPresetID: String? = nil,
        inputRouteProfileID: String? = nil,
        scalingOptionIDByDisplayID: [String: String] = [:],
        brightnessByDisplayID: [String: Double] = [:],
        powerStateByDisplayID: [String: DisplayPowerCommandState] = [:],
        alwaysAwakeEnabled: Bool? = nil,
        windowLayoutSnapshotID: String? = nil,
        windowSwitcherScope: WorkspaceWindowSwitcherScope? = nil,
        automationRuleIDs: [String] = [],
        scene: WorkspaceSceneSettings = WorkspaceSceneSettings(),
        isProtected: Bool = false
    ) {
        self.id = id
        self.name = name
        self.systemImage = systemImage
        self.deviceKind = deviceKind
        self.displayPresetID = displayPresetID
        self.inputRouteProfileID = inputRouteProfileID
        self.scalingOptionIDByDisplayID = scalingOptionIDByDisplayID
        self.brightnessByDisplayID = brightnessByDisplayID
        self.powerStateByDisplayID = powerStateByDisplayID
        self.alwaysAwakeEnabled = alwaysAwakeEnabled
        self.windowLayoutSnapshotID = windowLayoutSnapshotID
        self.windowSwitcherScope = windowSwitcherScope
        self.automationRuleIDs = automationRuleIDs
        self.scene = scene
        self.isProtected = isProtected
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case systemImage
        case deviceKind
        case displayPresetID
        case inputRouteProfileID
        case scalingOptionIDByDisplayID
        case brightnessByDisplayID
        case powerStateByDisplayID
        case alwaysAwakeEnabled
        case windowLayoutSnapshotID
        case windowSwitcherScope
        case automationRuleIDs
        case scene
        case isProtected
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try container.decode(String.self, forKey: .name)
        self.systemImage = try container.decodeIfPresent(String.self, forKey: .systemImage) ?? "rectangle.connected.to.line.below"
        self.deviceKind = try container.decodeIfPresent(WorkspaceProfileDeviceKind.self, forKey: .deviceKind) ?? .computer
        self.displayPresetID = try container.decodeIfPresent(String.self, forKey: .displayPresetID)
        self.inputRouteProfileID = try container.decodeIfPresent(String.self, forKey: .inputRouteProfileID)
        self.scalingOptionIDByDisplayID = try container.decodeIfPresent([String: String].self, forKey: .scalingOptionIDByDisplayID) ?? [:]
        self.brightnessByDisplayID = try container.decodeIfPresent([String: Double].self, forKey: .brightnessByDisplayID) ?? [:]
        self.powerStateByDisplayID = try container.decodeIfPresent([String: DisplayPowerCommandState].self, forKey: .powerStateByDisplayID) ?? [:]
        self.alwaysAwakeEnabled = try container.decodeIfPresent(Bool.self, forKey: .alwaysAwakeEnabled)
        self.windowLayoutSnapshotID = try container.decodeIfPresent(String.self, forKey: .windowLayoutSnapshotID)
        self.windowSwitcherScope = try container.decodeIfPresent(WorkspaceWindowSwitcherScope.self, forKey: .windowSwitcherScope)
        self.automationRuleIDs = try container.decodeIfPresent([String].self, forKey: .automationRuleIDs) ?? []
        self.scene = try container.decodeIfPresent(WorkspaceSceneSettings.self, forKey: .scene) ?? WorkspaceSceneSettings()
        self.isProtected = try container.decodeIfPresent(Bool.self, forKey: .isProtected) ?? false
    }
}

struct WorkspaceWindowSwitcherScope: Codable, Equatable, Sendable {
    var screenScope: WindowSwitcherScreenScope
    var spaceScope: WindowSwitcherSpaceScope
    var primaryShortcutScope: WindowSwitcherShortcutScope

    init(
        screenScope: WindowSwitcherScreenScope = .allDisplays,
        spaceScope: WindowSwitcherSpaceScope = .currentSpace,
        primaryShortcutScope: WindowSwitcherShortcutScope = .allWindows
    ) {
        self.screenScope = screenScope
        self.spaceScope = spaceScope
        self.primaryShortcutScope = primaryShortcutScope
    }

    init(settings: WindowSwitcherSettings) {
        self.init(
            screenScope: settings.screenScope,
            spaceScope: settings.spaceScope,
            primaryShortcutScope: settings.shortcuts.first { $0.id == WindowSwitcherShortcut.primary.id }?.scope ?? .allWindows
        )
    }

    func applying(to settings: WindowSwitcherSettings) -> WindowSwitcherSettings {
        var next = settings
        next.screenScope = screenScope
        next.spaceScope = spaceScope
        if let index = next.shortcuts.firstIndex(where: { $0.id == WindowSwitcherShortcut.primary.id }) {
            next.shortcuts[index].scope = primaryShortcutScope
        } else {
            var primary = WindowSwitcherShortcut.primary
            primary.scope = primaryShortcutScope
            next.shortcuts.insert(primary, at: 0)
        }
        return next.normalized()
    }
}

enum WorkspaceProfileDeviceKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case thisMac
    case secondMac
    case gamingPC
    case computer
    case console
    case mediaDevice
    case custom

    var id: String { rawValue }

    var title: String {
        switch self {
        case .thisMac:
            L10n.string("workspace.kind.thisMac", "Dieser Mac")
        case .secondMac:
            L10n.string("workspace.kind.secondMac", "Zweiter Mac")
        case .gamingPC:
            L10n.string("workspace.kind.gamingPC", "Gaming-PC")
        case .computer:
            L10n.string("workspace.kind.computer", "Computer")
        case .console:
            L10n.string("workspace.kind.console", "Konsole")
        case .mediaDevice:
            L10n.string("workspace.kind.mediaDevice", "Media Device")
        case .custom:
            L10n.string("workspace.kind.custom", "Benutzerdefiniert")
        }
    }

    var defaultSymbolName: String {
        switch self {
        case .thisMac:
            "laptopcomputer"
        case .secondMac:
            "desktopcomputer"
        case .gamingPC:
            "desktopcomputer"
        case .computer:
            "desktopcomputer"
        case .console:
            "gamecontroller"
        case .mediaDevice:
            "appletv"
        case .custom:
            "rectangle.connected.to.line.below"
        }
    }
}

extension WorkspaceProfile {
    static func defaultProfiles(
        localDeviceName: String,
        inputProfiles: [InputRoutingProfile]
    ) -> [WorkspaceProfile] {
        let routes = inputProfiles.isEmpty
            ? InputRoutingProfile.defaultProfiles(localDeviceName: localDeviceName)
            : inputProfiles
        let localRouteID = routes.first(where: { $0.id == InputRoutingProfile.localID })?.id ?? routes.first?.id
        let secondaryRouteID = routes.first(where: { $0.id == InputRoutingProfile.otherID })?.id ?? routes.dropFirst().first?.id
        var profiles = [
            WorkspaceProfile(
                id: "workspace-local",
                name: L10n.string("workspace.default.local", "Arbeitsplatz 1"),
                systemImage: "macbook",
                deviceKind: .thisMac,
                displayPresetID: DisplayPreset.extendedWorkspace.id,
                inputRouteProfileID: localRouteID,
                isProtected: true
            )
        ]

        if let secondaryRouteID {
            profiles.append(
                WorkspaceProfile(
                    id: "workspace-secondary-computer",
                    name: L10n.string("workspace.default.secondary", "Arbeitsplatz 2"),
                    systemImage: "desktopcomputer",
                    deviceKind: .secondMac,
                    displayPresetID: DisplayPreset.extendedWorkspace.id,
                    inputRouteProfileID: secondaryRouteID,
                    isProtected: false
                )
            )
        }

        return profiles
    }
}

extension WorkspaceProfile {
    var isUnconfiguredGeneratedSecondaryWorkspace: Bool {
        id == "workspace-secondary-computer" &&
            !isProtected &&
            deviceKind == .secondMac &&
            systemImage == "desktopcomputer" &&
            displayPresetID == DisplayPreset.extendedWorkspace.id &&
            scalingOptionIDByDisplayID.isEmpty &&
            brightnessByDisplayID.isEmpty &&
            powerStateByDisplayID.isEmpty &&
            alwaysAwakeEnabled == nil &&
            windowLayoutSnapshotID == nil &&
            windowSwitcherScope == nil &&
            automationRuleIDs.isEmpty &&
            scene.isEmpty &&
            ["Arbeitsplatz 2", "Workspace 2"].contains(name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

typealias InputRouteProfile = InputRoutingProfile
