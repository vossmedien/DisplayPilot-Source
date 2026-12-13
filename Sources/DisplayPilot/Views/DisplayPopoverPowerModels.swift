import SwiftUI

struct PowerDisplayTarget: Identifiable {
    let id: String
    let title: String
    let symbolName: String
    let backendTitle: String
    let status: DisplayActivationStatus
    let onTitle: String
    let offTitle: String
    let isOnDisabled: Bool
    let onWorkingID: String
    let offWorkingID: String
    let onPower: (Bool) -> Void
}

enum KnownDisplayPowerBackend {
    case lgWebOS
    case ddcCI
    case ddcPowerButtonOff
    case macOSOnly
}

enum DisplayActivationStatus {
    case active
    case inactive
    case unknown

    var title: String {
        switch self {
        case .active:
            L10n.string("power.status.active", "macOS: aktiv")
        case .inactive:
            L10n.string("power.status.inactive", "macOS: inaktiv")
        case .unknown:
            L10n.string("power.status.unknown", "macOS: unbekannt")
        }
    }

    var symbolName: String {
        switch self {
        case .active:
            "checkmark.circle.fill"
        case .inactive:
            "minus.circle"
        case .unknown:
            "questionmark.circle"
        }
    }

    var foregroundStyle: Color {
        switch self {
        case .active:
            .accentColor
        case .inactive:
            .secondary
        case .unknown:
            .orange
        }
    }
}
