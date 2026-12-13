import Foundation

enum AutomationCondition: Codable, Equatable, Sendable {
    case displayConnected(displayID: String)
    case displayActive(displayID: String)
    case externalDisplayActive(ManagedExternalDisplay)
    case workspaceScope(DisplayWorkspaceScope)
    case cursorOnDisplay(displayID: String)
    case workspaceProfileActive(profileID: String)
    case inputRouteProfileActive(profileID: String)
    case batteryLevel(thresholdPercent: Double, direction: AutomationThresholdDirection)
    case powerSource(AutomationPowerSource)
    case thermalState(atLeast: SystemThermalSeverity)
    case memoryPressure(atLeast: SystemMemoryPressureLevel)
    case freeStorageBelow(gigabytes: Double)
    case networkAvailability(isAvailable: Bool)
    case networkInterface(SystemNetworkInterfaceClass)
}

struct AutomationEvaluationState: Equatable, Sendable {
    var workspaceScope: DisplayWorkspaceScope?
    var activeExternalDisplays: Set<ManagedExternalDisplay>
    var activeDisplayKeys: Set<String>
    var activeWorkspaceProfileID: String?
    var activeInputRouteProfileID: String?
    var connectedDisplayKeys: Set<String>
    var cursorDisplayKeys: Set<String>
    var systemHealth: SystemHealthSnapshot?

    init(
        workspaceScope: DisplayWorkspaceScope? = nil,
        activeExternalDisplays: Set<ManagedExternalDisplay> = [],
        activeDisplayKeys: Set<String> = [],
        activeWorkspaceProfileID: String? = nil,
        activeInputRouteProfileID: String? = nil,
        connectedDisplayKeys: Set<String> = [],
        cursorDisplayKeys: Set<String> = [],
        systemHealth: SystemHealthSnapshot? = nil
    ) {
        self.workspaceScope = workspaceScope
        self.activeExternalDisplays = activeExternalDisplays
        self.activeDisplayKeys = activeDisplayKeys
        self.activeWorkspaceProfileID = activeWorkspaceProfileID
        self.activeInputRouteProfileID = activeInputRouteProfileID
        self.connectedDisplayKeys = connectedDisplayKeys
        self.cursorDisplayKeys = cursorDisplayKeys
        self.systemHealth = systemHealth
    }
}

enum AutomationConditionKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case displayConnected
    case displayActive
    case externalDisplayActive
    case workspaceScope
    case cursorOnDisplay
    case workspaceProfileActive
    case inputRouteProfileActive
    case batteryLevel
    case powerSource
    case thermalState
    case memoryPressure
    case freeStorage
    case networkAvailability
    case networkInterface

    var id: String { rawValue }

    var title: String {
        switch self {
        case .displayConnected:
            L10n.string("automation.condition.displayConnected", "Display verbunden")
        case .displayActive:
            L10n.string("automation.condition.displayActive", "Display aktiv")
        case .externalDisplayActive:
            L10n.string("automation.condition.externalDisplayActive", "Externes Display aktiv")
        case .workspaceScope:
            L10n.string("automation.condition.workspaceScope.title", "Display-Layout")
        case .cursorOnDisplay:
            L10n.string("automation.condition.cursorOnDisplay", "Cursor auf Display")
        case .workspaceProfileActive:
            L10n.string("automation.condition.profileActive", "Profil aktiv")
        case .inputRouteProfileActive:
            L10n.string("automation.condition.inputRouteActive", "Input-Route aktiv")
        case .batteryLevel:
            L10n.string("automation.condition.batteryLevel", "Akkustand")
        case .powerSource:
            L10n.string("automation.condition.powerSource", "Stromquelle")
        case .thermalState:
            L10n.string("automation.condition.thermal", "Thermal State")
        case .memoryPressure:
            L10n.string("automation.condition.memoryPressure", "Speicherdruck")
        case .freeStorage:
            L10n.string("automation.condition.freeStorage", "Freier Speicher")
        case .networkAvailability:
            L10n.string("automation.condition.networkAvailability", "Netzwerkstatus")
        case .networkInterface:
            L10n.string("automation.condition.networkInterface", "Netzwerktyp")
        }
    }

    static let userVisibleCases: [AutomationConditionKind] = [
        .displayConnected,
        .displayActive,
        .workspaceScope,
        .cursorOnDisplay,
        .workspaceProfileActive,
        .inputRouteProfileActive,
        .batteryLevel,
        .powerSource,
        .thermalState,
        .memoryPressure,
        .freeStorage,
        .networkAvailability,
        .networkInterface
    ]

    static func editorCases(including kind: AutomationConditionKind) -> [AutomationConditionKind] {
        if userVisibleCases.contains(kind) {
            return userVisibleCases
        }

        return userVisibleCases + [kind]
    }
}

extension AutomationCondition {
    var kind: AutomationConditionKind {
        switch self {
        case .displayConnected:
            .displayConnected
        case .displayActive:
            .displayActive
        case .externalDisplayActive:
            .externalDisplayActive
        case .workspaceScope:
            .workspaceScope
        case .cursorOnDisplay:
            .cursorOnDisplay
        case .workspaceProfileActive:
            .workspaceProfileActive
        case .inputRouteProfileActive:
            .inputRouteProfileActive
        case .batteryLevel:
            .batteryLevel
        case .powerSource:
            .powerSource
        case .thermalState:
            .thermalState
        case .memoryPressure:
            .memoryPressure
        case .freeStorageBelow:
            .freeStorage
        case .networkAvailability:
            .networkAvailability
        case .networkInterface:
            .networkInterface
        }
    }

    static func defaultCondition(for kind: AutomationConditionKind) -> AutomationCondition {
        switch kind {
        case .displayConnected:
            .displayConnected(displayID: DisplayIdentity.builtIn.id)
        case .displayActive:
            .displayActive(displayID: DisplayIdentity.builtIn.id)
        case .externalDisplayActive:
            .externalDisplayActive(.lg)
        case .workspaceScope:
            .workspaceScope(.all)
        case .cursorOnDisplay:
            .cursorOnDisplay(displayID: DisplayIdentity.builtIn.id)
        case .workspaceProfileActive:
            .workspaceProfileActive(profileID: "workspace-local")
        case .inputRouteProfileActive:
            .inputRouteProfileActive(profileID: InputRoutingProfile.localID)
        case .batteryLevel:
            .batteryLevel(thresholdPercent: 30, direction: .below)
        case .powerSource:
            .powerSource(.externalPower)
        case .thermalState:
            .thermalState(atLeast: .serious)
        case .memoryPressure:
            .memoryPressure(atLeast: .warning)
        case .freeStorage:
            .freeStorageBelow(gigabytes: 20)
        case .networkAvailability:
            .networkAvailability(isAvailable: true)
        case .networkInterface:
            .networkInterface(.wifi)
        }
    }

    var title: String {
        switch self {
        case .displayConnected:
            return L10n.string("automation.condition.displayConnected", "Display verbunden")
        case .displayActive:
            return L10n.string("automation.condition.displayActive", "Display aktiv")
        case .externalDisplayActive(let display):
            return L10n.format("automation.condition.externalActive", "%@ aktiv", display.identity.name)
        case .workspaceScope(let scope):
            return L10n.format("automation.condition.workspaceScope", "Display-Layout: %@", scope.title)
        case .cursorOnDisplay:
            return L10n.string("automation.condition.cursorOnDisplay", "Cursor auf Display")
        case .workspaceProfileActive:
            return L10n.string("automation.condition.profileActive", "Profil aktiv")
        case .inputRouteProfileActive:
            return L10n.string("automation.condition.inputRouteActive", "Input-Route aktiv")
        case .batteryLevel(let threshold, let direction):
            return L10n.format(
                direction == .below ? "automation.condition.batteryBelow" : "automation.condition.batteryAbove",
                direction == .below ? "Akku unter %.0f %%" : "Akku über %.0f %%",
                threshold
            )
        case .powerSource(let source):
            return source == .externalPower
                ? L10n.string("automation.condition.externalPower", "Am Netzteil")
                : L10n.string("automation.condition.batteryPower", "Im Batteriebetrieb")
        case .thermalState(let threshold):
            return L10n.format("automation.condition.thermalAtLeast", "Thermal State mindestens %@", threshold.localizedTitle)
        case .memoryPressure(let threshold):
            return L10n.format("automation.condition.memoryAtLeast", "Speicherdruck mindestens %@", threshold.localizedTitle)
        case .freeStorageBelow(let gigabytes):
            return L10n.format("automation.condition.freeStorageBelow", "Freier Speicher unter %.0f GB", gigabytes)
        case .networkAvailability(let available):
            return available
                ? L10n.string("automation.condition.networkAvailable", "Netzwerk verfügbar")
                : L10n.string("automation.condition.networkUnavailable", "Netzwerk nicht verfügbar")
        case .networkInterface(let interface):
            return L10n.format("automation.condition.networkInterfaceValue", "Netzwerktyp: %@", interface.localizedTitle)
        }
    }

    func isSatisfied(by state: AutomationEvaluationState) -> Bool {
        switch self {
        case .displayConnected(let displayID):
            return state.connectedDisplayKeys.contains(displayID)
        case .displayActive(let displayID):
            return state.activeDisplayKeys.contains(displayID)
        case .externalDisplayActive(let display):
            return state.activeExternalDisplays.contains(display)
        case .workspaceScope(let scope):
            return state.workspaceScope == scope
        case .cursorOnDisplay(let displayID):
            return state.cursorDisplayKeys.contains(displayID)
        case .workspaceProfileActive(let profileID):
            return state.activeWorkspaceProfileID == profileID
        case .inputRouteProfileActive(let profileID):
            return state.activeInputRouteProfileID == profileID
        case .batteryLevel(let threshold, let direction):
            guard let value = state.systemHealth?.batteryLevelPercent else { return false }
            return direction == .below ? value < threshold : value > threshold
        case .powerSource(let source):
            return state.systemHealth?.powerSource == source
        case .thermalState(let threshold):
            guard let value = state.systemHealth?.thermalState else { return false }
            return value >= threshold
        case .memoryPressure(let threshold):
            guard let value = state.systemHealth?.memoryPressure else { return false }
            return value >= threshold
        case .freeStorageBelow(let gigabytes):
            guard let bytes = state.systemHealth?.freeStorageBytes else { return false }
            return Double(bytes) < gigabytes * 1_000_000_000
        case .networkAvailability(let available):
            return state.systemHealth?.networkAvailable == available
        case .networkInterface(let interface):
            return state.systemHealth?.networkInterfaceClass == interface
        }
    }
}
