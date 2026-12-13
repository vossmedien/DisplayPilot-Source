import Foundation

struct AutomationRule: Identifiable, Codable, Equatable, Sendable {
    var id: String
    var name: String
    var isEnabled: Bool
    var trigger: AutomationTrigger
    var conditions: [AutomationCondition]
    var actions: [AutomationAction]
    var debounceMilliseconds: Int
    var cooldownMilliseconds: Int
    var isDryRun: Bool
    var isProtected: Bool

    init(
        id: String = UUID().uuidString,
        name: String,
        isEnabled: Bool = true,
        trigger: AutomationTrigger,
        conditions: [AutomationCondition] = [],
        actions: [AutomationAction] = [],
        debounceMilliseconds: Int = 750,
        cooldownMilliseconds: Int = 0,
        isDryRun: Bool = false,
        isProtected: Bool = false
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.trigger = trigger
        self.conditions = conditions
        self.actions = actions
        self.debounceMilliseconds = debounceMilliseconds
        self.cooldownMilliseconds = cooldownMilliseconds
        self.isDryRun = isDryRun
        self.isProtected = isProtected
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case isEnabled
        case trigger
        case conditions
        case actions
        case debounceMilliseconds
        case cooldownMilliseconds
        case isDryRun
        case isProtected
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decodeIfPresent(String.self, forKey: .id) ?? UUID().uuidString
        self.name = try container.decode(String.self, forKey: .name)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        self.trigger = try container.decode(AutomationTrigger.self, forKey: .trigger)
        self.conditions = try container.decodeIfPresent([AutomationCondition].self, forKey: .conditions) ?? []
        self.actions = try container.decodeIfPresent([AutomationAction].self, forKey: .actions) ?? []
        self.debounceMilliseconds = try container.decodeIfPresent(Int.self, forKey: .debounceMilliseconds) ?? 750
        self.cooldownMilliseconds = try container.decodeIfPresent(Int.self, forKey: .cooldownMilliseconds) ?? 0
        self.isDryRun = try container.decodeIfPresent(Bool.self, forKey: .isDryRun) ?? false
        self.isProtected = try container.decodeIfPresent(Bool.self, forKey: .isProtected) ?? false
    }
}
