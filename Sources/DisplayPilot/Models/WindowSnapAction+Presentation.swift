import Foundation

extension WindowSnapAction {
    var title: String {
        switch self {
        case .leftHalf: L10n.string("windows.snap.leftHalf", "Links")
        case .rightHalf: L10n.string("windows.snap.rightHalf", "Rechts")
        case .topHalf: L10n.string("windows.snap.topHalf", "Oben")
        case .bottomHalf: L10n.string("windows.snap.bottomHalf", "Unten")
        case .topLeftQuarter: L10n.string("windows.snap.topLeftQuarter", "Oben links")
        case .topRightQuarter: L10n.string("windows.snap.topRightQuarter", "Oben rechts")
        case .bottomLeftQuarter: L10n.string("windows.snap.bottomLeftQuarter", "Unten links")
        case .bottomRightQuarter: L10n.string("windows.snap.bottomRightQuarter", "Unten rechts")
        case .leftThird: L10n.string("windows.snap.leftThird", "Linkes Drittel")
        case .centerThird: L10n.string("windows.snap.centerThird", "Mitte")
        case .rightThird: L10n.string("windows.snap.rightThird", "Rechtes Drittel")
        case .leftTwoThirds: L10n.string("windows.snap.leftTwoThirds", "Linke zwei Drittel")
        case .rightTwoThirds: L10n.string("windows.snap.rightTwoThirds", "Rechte zwei Drittel")
        case .topThird: L10n.string("windows.snap.topThird", "Oberes Drittel")
        case .middleThird: L10n.string("windows.snap.middleThird", "Mittleres Drittel")
        case .bottomThird: L10n.string("windows.snap.bottomThird", "Unteres Drittel")
        case .topTwoThirds: L10n.string("windows.snap.topTwoThirds", "Obere zwei Drittel")
        case .bottomTwoThirds: L10n.string("windows.snap.bottomTwoThirds", "Untere zwei Drittel")
        case .center: L10n.string("windows.snap.center", "Zentrieren")
        case .grow: L10n.string("windows.snap.grow", "Größer")
        case .shrink: L10n.string("windows.snap.shrink", "Kleiner")
        case .maximize: L10n.string("windows.snap.maximize", "Maximieren")
        case .almostMaximize: L10n.string("windows.snap.almostMaximize", "Fast maximieren")
        case .maximizeWidth: L10n.string("windows.snap.maximizeWidth", "Breite maximieren")
        case .maximizeHeight: L10n.string("windows.snap.maximizeHeight", "Höhe maximieren")
        case .nextDisplay: L10n.string("windows.snap.nextDisplay", "Nächstes Display")
        case .previousDisplay: L10n.string("windows.snap.previousDisplay", "Vorheriges Display")
        case .cycleHalves: L10n.string("windows.snap.cycleHalves", "Hälften durchschalten")
        case .cycleThirds: L10n.string("windows.snap.cycleThirds", "Drittel durchschalten")
        case .cycleVerticalThirds: L10n.string("windows.snap.cycleVerticalThirds", "Vertikale Drittel durchschalten")
        case .cycleTwoThirds: L10n.string("windows.snap.cycleTwoThirds", "Zwei Drittel durchschalten")
        case .cycleQuarters: L10n.string("windows.snap.cycleQuarters", "Viertel durchschalten")
        }
    }

    var symbolName: String {
        switch self {
        case .leftHalf:
            "rectangle.leadinghalf.inset.filled"
        case .rightHalf:
            "rectangle.trailinghalf.inset.filled"
        case .topHalf, .topThird, .topTwoThirds, .cycleVerticalThirds:
            "rectangle.tophalf.inset.filled"
        case .bottomHalf, .bottomThird, .bottomTwoThirds:
            "rectangle.bottomhalf.inset.filled"
        case .topLeftQuarter:
            "arrow.up.left.square"
        case .topRightQuarter:
            "arrow.up.right.square"
        case .bottomLeftQuarter:
            "arrow.down.left.square"
        case .bottomRightQuarter:
            "arrow.down.right.square"
        case .leftThird, .leftTwoThirds, .rightThird, .rightTwoThirds, .cycleThirds, .cycleTwoThirds:
            "rectangle.split.3x1"
        case .centerThird, .middleThird, .center:
            "rectangle.center.inset.filled"
        case .grow:
            "plus.square"
        case .shrink:
            "minus.square"
        case .maximize:
            "arrow.up.left.and.arrow.down.right.square"
        case .almostMaximize:
            "arrow.up.left.and.arrow.down.right.square"
        case .maximizeWidth:
            "arrow.left.and.right.square"
        case .maximizeHeight:
            "arrow.up.and.down.square"
        case .nextDisplay:
            "arrow.right.square"
        case .previousDisplay:
            "arrow.left.square"
        case .cycleHalves:
            "rectangle.2.swap"
        case .cycleQuarters:
            "rectangle.grid.2x2"
        }
    }
}
