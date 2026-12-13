import Foundation

struct SystemHealthSettings: Codable, Equatable, Sendable {
    var isEnabled: Bool

    init(isEnabled: Bool = false) {
        self.isEnabled = isEnabled
    }

    func normalized() -> Self {
        self
    }
}

enum SystemThermalSeverity: String, Codable, CaseIterable, Identifiable, Comparable, Sendable {
    case nominal
    case fair
    case serious
    case critical

    var id: String { rawValue }
    var rank: Int {
        switch self {
        case .nominal: 0
        case .fair: 1
        case .serious: 2
        case .critical: 3
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    var localizedTitle: String {
        switch self {
        case .nominal: L10n.string("systemHealth.thermal.nominal", "Normal")
        case .fair: L10n.string("systemHealth.thermal.fair", "Erhöht")
        case .serious: L10n.string("systemHealth.thermal.serious", "Ernst")
        case .critical: L10n.string("systemHealth.thermal.critical", "Kritisch")
        }
    }

    init(_ state: ProcessInfo.ThermalState) {
        switch state {
        case .nominal: self = .nominal
        case .fair: self = .fair
        case .serious: self = .serious
        case .critical: self = .critical
        @unknown default: self = .fair
        }
    }
}

enum SystemMemoryPressureLevel: String, Codable, CaseIterable, Identifiable, Comparable, Sendable {
    case normal
    case warning
    case critical

    var id: String { rawValue }
    var rank: Int {
        switch self {
        case .normal: 0
        case .warning: 1
        case .critical: 2
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rank < rhs.rank }

    var localizedTitle: String {
        switch self {
        case .normal: L10n.string("systemHealth.memory.normal", "Normal")
        case .warning: L10n.string("systemHealth.memory.warning", "Warnung")
        case .critical: L10n.string("systemHealth.memory.critical", "Kritisch")
        }
    }
}

enum SystemNetworkInterfaceClass: String, Codable, CaseIterable, Identifiable, Sendable {
    case wifi
    case wiredEthernet
    case cellular
    case loopback
    case other
    case unavailable

    var id: String { rawValue }

    var localizedTitle: String {
        switch self {
        case .wifi: "WLAN"
        case .wiredEthernet: L10n.string("systemHealth.network.ethernet", "Ethernet")
        case .cellular: L10n.string("systemHealth.network.cellular", "Mobilfunk")
        case .loopback: "Loopback"
        case .other: L10n.string("systemHealth.network.other", "Andere")
        case .unavailable: L10n.string("systemHealth.network.unavailable", "Nicht verfügbar")
        }
    }
}

enum AutomationThresholdDirection: String, Codable, CaseIterable, Identifiable, Sendable {
    case below
    case above

    var id: String { rawValue }
}

struct SystemHealthSnapshot: Codable, Equatable, Sendable {
    var batteryLevelPercent: Double?
    var powerSource: AutomationPowerSource?
    var thermalState: SystemThermalSeverity?
    var memoryPressure: SystemMemoryPressureLevel?
    var freeStorageBytes: Int64?
    var networkAvailable: Bool?
    var networkInterfaceClass: SystemNetworkInterfaceClass?
    var updatedAt: Date

    init(
        batteryLevelPercent: Double? = nil,
        powerSource: AutomationPowerSource? = nil,
        thermalState: SystemThermalSeverity? = nil,
        memoryPressure: SystemMemoryPressureLevel? = nil,
        freeStorageBytes: Int64? = nil,
        networkAvailable: Bool? = nil,
        networkInterfaceClass: SystemNetworkInterfaceClass? = nil,
        updatedAt: Date = Date()
    ) {
        self.batteryLevelPercent = batteryLevelPercent
        self.powerSource = powerSource
        self.thermalState = thermalState
        self.memoryPressure = memoryPressure
        self.freeStorageBytes = freeStorageBytes
        self.networkAvailable = networkAvailable
        self.networkInterfaceClass = networkInterfaceClass
        self.updatedAt = updatedAt
    }
}

struct SystemHealthDemand: OptionSet, Equatable, Sendable {
    let rawValue: Int

    static let power = Self(rawValue: 1 << 0)
    static let thermal = Self(rawValue: 1 << 1)
    static let memory = Self(rawValue: 1 << 2)
    static let storage = Self(rawValue: 1 << 3)
    static let network = Self(rawValue: 1 << 4)
    static let all: Self = [.power, .thermal, .memory, .storage, .network]
}
