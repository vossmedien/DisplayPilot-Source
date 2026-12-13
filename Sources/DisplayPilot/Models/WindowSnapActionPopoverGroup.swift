import Foundation

enum WindowSnapActionPopoverGroup: String, CaseIterable, Identifiable, Sendable {
    case primary
    case cycles
    case advanced

    var id: String { rawValue }

    var title: String {
        switch self {
        case .primary:
            L10n.string("windows.snap.group.primary", "Direkt")
        case .cycles:
            L10n.string("windows.snap.group.cycles", "Durchschalten")
        case .advanced:
            L10n.string("windows.snap.group.advanced", "Weitere Positionen")
        }
    }

    var actions: [WindowSnapAction] {
        switch self {
        case .primary:
            [
                .leftHalf, .rightHalf, .topHalf, .bottomHalf,
                .center, .grow, .shrink, .maximize, .almostMaximize,
                .maximizeWidth, .maximizeHeight
            ]
        case .cycles:
            [.cycleHalves, .cycleThirds, .cycleVerticalThirds, .cycleTwoThirds, .cycleQuarters, .nextDisplay, .previousDisplay]
        case .advanced:
            [
                .topLeftQuarter, .topRightQuarter, .bottomLeftQuarter, .bottomRightQuarter,
                .leftThird, .centerThird, .rightThird, .leftTwoThirds, .rightTwoThirds,
                .topThird, .middleThird, .bottomThird, .topTwoThirds, .bottomTwoThirds
            ]
        }
    }

    var gridMinimumWidth: CGFloat {
        switch self {
        case .primary:
            76
        case .cycles:
            96
        case .advanced:
            86
        }
    }

    static var defaultVisibleGroups: [WindowSnapActionPopoverGroup] {
        [.primary, .cycles]
    }

    static var groupedActions: [WindowSnapAction] {
        allCases.flatMap(\.actions)
    }
}
