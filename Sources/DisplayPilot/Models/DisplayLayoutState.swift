import Foundation

enum DisplayLayoutState: Equatable, Sendable {
    case unknown
    case builtInMirrored
    case builtInAndLG
    case builtInAndUltrawide
    case extended
    case partial(activeDisplayCount: Int, totalExternalDisplayCount: Int)

    var title: String {
        switch self {
        case .unknown:
            L10n.string("layout.state.unknown", "Unbekannt")
        case .builtInMirrored:
            L10n.string("layout.state.builtInOnly", "Nur MacBook sichtbar")
        case .builtInAndLG:
            "MacBook + LG"
        case .builtInAndUltrawide:
            "MacBook + 34 Zoll"
        case .extended:
            L10n.string("layout.allDisplays", "Alle Displays")
        case .partial(let activeDisplayCount, let totalExternalDisplayCount):
            L10n.format("layout.state.partial", "%d von %d externen Displays", activeDisplayCount, totalExternalDisplayCount)
        }
    }

    var isMirrored: Bool {
        self == .builtInMirrored
    }

    var activeExternalDisplays: Set<ManagedExternalDisplay>? {
        workspaceScope?.activeExternalDisplays
    }

    var workspaceScope: DisplayWorkspaceScope? {
        switch self {
        case .unknown:
            nil
        case .builtInMirrored:
            .builtInOnly
        case .builtInAndLG:
            .builtInAndLG
        case .builtInAndUltrawide:
            .builtInAndUltrawide
        case .extended:
            .all
        case .partial:
            nil
        }
    }
}
