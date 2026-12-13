enum DisplayPowerCommandState: String, Codable, Sendable {
    case unknown
    case on
    case off
}

enum DDCPhysicalPowerStrategy: String, CaseIterable, Codable, Identifiable, Sendable {
    case standby
    case powerButtonOff

    var id: String { rawValue }

    var title: String {
        switch self {
        case .standby:
            L10n.string("power.strategy.standby", "DDC Standby")
        case .powerButtonOff:
            L10n.string("power.strategy.powerButtonOff", "DDC Power Button Off")
        }
    }

    var detail: String {
        switch self {
        case .standby:
            L10n.string("power.strategy.standby.help", "Sanfter DPMS-Standby. Manche Monitore wachen durch aktives Signal wieder auf.")
        case .powerButtonOff:
            L10n.string("power.strategy.powerButtonOff.help", "Harter Power-Off-Befehl. Je nach Monitor kann manuelles Einschalten nötig sein.")
        }
    }

    var offVCPValue: UInt16 {
        switch self {
        case .standby:
            0x04
        case .powerButtonOff:
            0x05
        }
    }
}
