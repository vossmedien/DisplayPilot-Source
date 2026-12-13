import Foundation

extension AlwaysAwakeDuration {
    var localizedTitle: String {
        switch self {
        case .oneHour:
            L10n.string("alwaysAwake.duration.oneHour", "1 Stunde")
        case .threeHours:
            L10n.string("alwaysAwake.duration.threeHours", "3 Stunden")
        case .sixHours:
            L10n.string("alwaysAwake.duration.sixHours", "6 Stunden")
        case .indefinite:
            L10n.string("alwaysAwake.duration.indefinite", "Unbegrenzt")
        }
    }

    var systemImage: String {
        switch self {
        case .oneHour:
            "clock"
        case .threeHours:
            "clock.badge"
        case .sixHours:
            "clock.badge.checkmark"
        case .indefinite:
            "infinity"
        }
    }
}

extension ClosedDisplayReadiness {
    var localizedStatusTitle: String {
        if isReady {
            return L10n.string("alwaysAwake.closedDisplay.ready", "Bereit zum Zuklappen")
        }
        if !isMacLaptop {
            return L10n.string("alwaysAwake.closedDisplay.notLaptop", "Nur auf MacBooks verfügbar")
        }
        if externalDisplayCount == 0 {
            return L10n.string("alwaysAwake.closedDisplay.needsDisplay", "Externes Display fehlt")
        }
        return L10n.string("alwaysAwake.closedDisplay.needsPower", "Stromversorgung fehlt")
    }
}
