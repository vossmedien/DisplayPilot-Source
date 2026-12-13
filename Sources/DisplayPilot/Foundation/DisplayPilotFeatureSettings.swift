import Foundation

struct SetupAssistantSettings: Codable, Equatable, Sendable {
    var isCompleted: Bool
    var completedAt: Date?

    init(isCompleted: Bool = false, completedAt: Date? = nil) {
        self.isCompleted = isCompleted
        self.completedAt = completedAt
    }
}

struct InputControlSettings: Codable, Equatable, Sendable {
    var lgHost: String
    var lgClientKey: String
    var lgMACAddress: String
    var lgUsesSecureWebSocket: Bool
    var routingProfiles: [InputRoutingProfile]

    init(
        lgHost: String = "",
        lgClientKey: String = "",
        lgMACAddress: String = "",
        lgUsesSecureWebSocket: Bool = true,
        routingProfiles: [InputRoutingProfile] = []
    ) {
        self.lgHost = lgHost
        self.lgClientKey = lgClientKey
        self.lgMACAddress = lgMACAddress
        self.lgUsesSecureWebSocket = lgUsesSecureWebSocket
        self.routingProfiles = routingProfiles
    }

    private enum CodingKeys: String, CodingKey {
        case lgHost
        case lgClientKey
        case lgMACAddress
        case lgUsesSecureWebSocket
        case routingProfiles
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.lgHost = try container.decodeIfPresent(String.self, forKey: .lgHost) ?? ""
        self.lgClientKey = try container.decodeIfPresent(String.self, forKey: .lgClientKey) ?? ""
        self.lgMACAddress = try container.decodeIfPresent(String.self, forKey: .lgMACAddress) ?? ""
        self.lgUsesSecureWebSocket = try container.decodeIfPresent(Bool.self, forKey: .lgUsesSecureWebSocket) ?? true
        self.routingProfiles = try container.decodeIfPresent([InputRoutingProfile].self, forKey: .routingProfiles) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(lgUsesSecureWebSocket, forKey: .lgUsesSecureWebSocket)
        try container.encode(routingProfiles, forKey: .routingProfiles)
    }
}

struct PowerControlSettings: Codable, Equatable, Sendable {
    var ultrawideUsesPhysicalPower: Bool
    var ultrawidePhysicalPowerStrategy: DDCPhysicalPowerStrategy
    var physicalPowerByDisplayID: [String: DisplayPhysicalPowerSettings]
    var stateByTargetID: [String: DisplayPowerCommandState]

    init(
        ultrawideUsesPhysicalPower: Bool = false,
        ultrawidePhysicalPowerStrategy: DDCPhysicalPowerStrategy = .standby,
        physicalPowerByDisplayID: [String: DisplayPhysicalPowerSettings] = [:],
        stateByTargetID: [String: DisplayPowerCommandState] = [:]
    ) {
        self.ultrawideUsesPhysicalPower = ultrawideUsesPhysicalPower
        self.ultrawidePhysicalPowerStrategy = ultrawidePhysicalPowerStrategy
        self.physicalPowerByDisplayID = physicalPowerByDisplayID
        self.stateByTargetID = stateByTargetID
    }

    private enum CodingKeys: String, CodingKey {
        case ultrawideUsesPhysicalPower
        case ultrawidePhysicalPowerStrategy
        case physicalPowerByDisplayID
        case stateByTargetID
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.ultrawideUsesPhysicalPower = try container.decodeIfPresent(Bool.self, forKey: .ultrawideUsesPhysicalPower) ?? false
        self.ultrawidePhysicalPowerStrategy = try container.decodeIfPresent(DDCPhysicalPowerStrategy.self, forKey: .ultrawidePhysicalPowerStrategy) ?? .standby
        self.physicalPowerByDisplayID = try container.decodeIfPresent([String: DisplayPhysicalPowerSettings].self, forKey: .physicalPowerByDisplayID) ?? [:]
        self.stateByTargetID = try container.decodeIfPresent([String: DisplayPowerCommandState].self, forKey: .stateByTargetID) ?? [:]
    }
}

struct DisplayPhysicalPowerSettings: Codable, Equatable, Sendable {
    var usesPhysicalPower: Bool
    var strategy: DDCPhysicalPowerStrategy

    init(usesPhysicalPower: Bool = false, strategy: DDCPhysicalPowerStrategy = .standby) {
        self.usesPhysicalPower = usesPhysicalPower
        self.strategy = strategy
    }
}

enum AlwaysAwakeDuration: String, Codable, CaseIterable, Equatable, Sendable {
    case oneHour
    case threeHours
    case sixHours
    case indefinite

    var timeInterval: TimeInterval? {
        switch self {
        case .oneHour:
            60 * 60
        case .threeHours:
            3 * 60 * 60
        case .sixHours:
            6 * 60 * 60
        case .indefinite:
            nil
        }
    }

    func expirationDate(startingAt date: Date) -> Date? {
        timeInterval.map(date.addingTimeInterval)
    }
}

struct AlwaysAwakeSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool
    var preventsDisplaySleep: Bool
    var preventsSystemSleep: Bool
    var preventsScreenSaver: Bool
    var defaultDuration: AlwaysAwakeDuration
    var activeUntil: Date?
    var closedDisplayModeEnabled: Bool

    var hasEnabledPrevention: Bool {
        preventsDisplaySleep || preventsSystemSleep || preventsScreenSaver
    }

    init(
        isEnabled: Bool = false,
        preventsDisplaySleep: Bool = true,
        preventsSystemSleep: Bool = true,
        preventsScreenSaver: Bool = true,
        defaultDuration: AlwaysAwakeDuration = .oneHour,
        activeUntil: Date? = nil,
        closedDisplayModeEnabled: Bool = false
    ) {
        self.isEnabled = isEnabled
        self.preventsDisplaySleep = preventsDisplaySleep
        self.preventsSystemSleep = preventsSystemSleep
        self.preventsScreenSaver = preventsScreenSaver
        self.defaultDuration = defaultDuration
        self.activeUntil = activeUntil
        self.closedDisplayModeEnabled = closedDisplayModeEnabled
    }

    enum CodingKeys: String, CodingKey {
        case isEnabled
        case preventsDisplaySleep
        case preventsSystemSleep
        case preventsScreenSaver
        case defaultDuration
        case activeUntil
        case closedDisplayModeEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? false
        self.preventsDisplaySleep = try container.decodeIfPresent(Bool.self, forKey: .preventsDisplaySleep) ?? true
        self.preventsSystemSleep = try container.decodeIfPresent(Bool.self, forKey: .preventsSystemSleep) ?? true
        self.preventsScreenSaver = try container.decodeIfPresent(Bool.self, forKey: .preventsScreenSaver) ?? true
        self.defaultDuration = try container.decodeIfPresent(AlwaysAwakeDuration.self, forKey: .defaultDuration) ?? .indefinite
        self.activeUntil = try container.decodeIfPresent(Date.self, forKey: .activeUntil)
        self.closedDisplayModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .closedDisplayModeEnabled) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isEnabled, forKey: .isEnabled)
        try container.encode(preventsDisplaySleep, forKey: .preventsDisplaySleep)
        try container.encode(preventsSystemSleep, forKey: .preventsSystemSleep)
        try container.encode(preventsScreenSaver, forKey: .preventsScreenSaver)
        try container.encode(defaultDuration, forKey: .defaultDuration)
        try container.encodeIfPresent(activeUntil, forKey: .activeUntil)
        try container.encode(closedDisplayModeEnabled, forKey: .closedDisplayModeEnabled)
    }
}

struct AutomationSettings: Codable, Equatable, Sendable {
    var rules: [AutomationRule]
    var selectedRuleID: String?
    var advancedModeEnabled: Bool

    init(
        rules: [AutomationRule] = AutomationRule.defaultRules(),
        selectedRuleID: String? = nil,
        advancedModeEnabled: Bool = false
    ) {
        self.rules = rules
        self.selectedRuleID = selectedRuleID ?? rules.first?.id
        self.advancedModeEnabled = advancedModeEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case rules
        case selectedRuleID
        case advancedModeEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.rules = try container.decodeIfPresent([AutomationRule].self, forKey: .rules) ?? []
        self.selectedRuleID = try container.decodeIfPresent(String.self, forKey: .selectedRuleID)
        self.advancedModeEnabled = try container.decodeIfPresent(Bool.self, forKey: .advancedModeEnabled) ?? false
    }
}
