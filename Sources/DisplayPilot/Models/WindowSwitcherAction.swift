import Foundation

enum WindowSwitcherAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case focus
    case close
    case minimizeOrRestore
    case hideOrShowApp
    case toggleFullscreen
    case moveToCurrentDisplay
    case snapLeftHalf
    case snapRightHalf
    case snapTopHalf
    case snapBottomHalf
    case snapTopLeftQuarter
    case snapTopRightQuarter
    case snapBottomLeftQuarter
    case snapBottomRightQuarter
    case snapLeftThird
    case snapCenterThird
    case snapRightThird
    case snapLeftTwoThirds
    case snapRightTwoThirds
    case snapTopThird
    case snapMiddleThird
    case snapBottomThird
    case snapTopTwoThirds
    case snapBottomTwoThirds
    case snapCenter
    case snapGrow
    case snapShrink
    case snapMaximize
    case snapAlmostMaximize
    case snapMaximizeWidth
    case snapMaximizeHeight
    case snapNextDisplay
    case snapPreviousDisplay
    case snapCycleHalves
    case snapCycleThirds
    case snapCycleVerticalThirds
    case snapCycleTwoThirds
    case snapCycleQuarters
    case undoLastWindowChange
    case saveWindowPosition
    case saveWindowLayout

    var id: String { rawValue }

    static var configurableActions: [WindowSwitcherAction] {
        allCases.filter { !$0.isLegacyHiddenAction }
    }

    static var defaultEnabledActions: [WindowSwitcherAction] {
        configurableActions
    }

    var isLegacyHiddenAction: Bool {
        self == .hideOrShowApp
    }

    /// Selection, close and minimize are intrinsic switcher actions. Layout,
    /// display-transfer and fullscreen mutations additionally belong to the
    /// independently switchable window-management module.
    var requiresWindowManagementAccess: Bool {
        switch self {
        case .focus, .close, .minimizeOrRestore, .hideOrShowApp:
            false
        default:
            true
        }
    }

    var title: String {
        switch self {
        case .focus:
            L10n.string("windowSwitcher.action.focus", "Fokussieren")
        case .close:
            L10n.string("windowSwitcher.action.close", "Schließen")
        case .minimizeOrRestore:
            L10n.string("windowSwitcher.action.minimize", "Minimieren")
        case .hideOrShowApp:
            L10n.string("windowSwitcher.action.hideApp", "Fenster ausblenden")
        case .toggleFullscreen:
            L10n.string("windowSwitcher.action.fullscreen.button", "Vollbild")
        case .moveToCurrentDisplay:
            L10n.string("windowSwitcher.action.currentDisplay", "Auf dieses Display")
        case .snapLeftHalf:
            L10n.string("windowSwitcher.action.snapLeftHalf", "Linke Hälfte")
        case .snapRightHalf:
            L10n.string("windowSwitcher.action.snapRightHalf", "Rechte Hälfte")
        case .snapTopHalf:
            L10n.string("windowSwitcher.action.snapTopHalf", "Obere Hälfte")
        case .snapBottomHalf:
            L10n.string("windowSwitcher.action.snapBottomHalf", "Untere Hälfte")
        case .snapTopLeftQuarter:
            L10n.string("windowSwitcher.action.snapTopLeftQuarter", "Oben links")
        case .snapTopRightQuarter:
            L10n.string("windowSwitcher.action.snapTopRightQuarter", "Oben rechts")
        case .snapBottomLeftQuarter:
            L10n.string("windowSwitcher.action.snapBottomLeftQuarter", "Unten links")
        case .snapBottomRightQuarter:
            L10n.string("windowSwitcher.action.snapBottomRightQuarter", "Unten rechts")
        case .snapLeftThird:
            L10n.string("windowSwitcher.action.snapLeftThird", "Linkes Drittel")
        case .snapCenterThird:
            L10n.string("windowSwitcher.action.snapCenterThird", "Mittleres Drittel")
        case .snapRightThird:
            L10n.string("windowSwitcher.action.snapRightThird", "Rechtes Drittel")
        case .snapLeftTwoThirds:
            L10n.string("windowSwitcher.action.snapLeftTwoThirds", "Linke zwei Drittel")
        case .snapRightTwoThirds:
            L10n.string("windowSwitcher.action.snapRightTwoThirds", "Rechte zwei Drittel")
        case .snapTopThird:
            L10n.string("windowSwitcher.action.snapTopThird", "Oberes Drittel")
        case .snapMiddleThird:
            L10n.string("windowSwitcher.action.snapMiddleThird", "Mittleres Drittel")
        case .snapBottomThird:
            L10n.string("windowSwitcher.action.snapBottomThird", "Unteres Drittel")
        case .snapTopTwoThirds:
            L10n.string("windowSwitcher.action.snapTopTwoThirds", "Obere zwei Drittel")
        case .snapBottomTwoThirds:
            L10n.string("windowSwitcher.action.snapBottomTwoThirds", "Untere zwei Drittel")
        case .snapCenter:
            L10n.string("windowSwitcher.action.snapCenter", "Zentrieren")
        case .snapGrow:
            L10n.string("windowSwitcher.action.snapGrow", "Größer")
        case .snapShrink:
            L10n.string("windowSwitcher.action.snapShrink", "Kleiner")
        case .snapMaximize:
            L10n.string("windowSwitcher.action.snapMaximize", "Maximieren")
        case .snapAlmostMaximize:
            L10n.string("windowSwitcher.action.snapAlmostMaximize", "Fast maximieren")
        case .snapMaximizeWidth:
            L10n.string("windowSwitcher.action.snapMaximizeWidth", "Breite maximieren")
        case .snapMaximizeHeight:
            L10n.string("windowSwitcher.action.snapMaximizeHeight", "Höhe maximieren")
        case .snapNextDisplay:
            L10n.string("windowSwitcher.action.snapNextDisplay", "Nächstes Display")
        case .snapPreviousDisplay:
            L10n.string("windowSwitcher.action.snapPreviousDisplay", "Vorheriges Display")
        case .snapCycleHalves:
            L10n.string("windowSwitcher.action.snapCycleHalves", "Hälften durchschalten")
        case .snapCycleThirds:
            L10n.string("windowSwitcher.action.snapCycleThirds", "Drittel durchschalten")
        case .snapCycleVerticalThirds:
            L10n.string("windowSwitcher.action.snapCycleVerticalThirds", "Vertikale Drittel durchschalten")
        case .snapCycleTwoThirds:
            L10n.string("windowSwitcher.action.snapCycleTwoThirds", "Zwei Drittel durchschalten")
        case .snapCycleQuarters:
            L10n.string("windowSwitcher.action.snapCycleQuarters", "Viertel durchschalten")
        case .undoLastWindowChange:
            L10n.string("windowSwitcher.action.undoWindowChange", "Rückgängig")
        case .saveWindowPosition:
            L10n.string("windowSwitcher.action.savePosition", "Position speichern")
        case .saveWindowLayout:
            L10n.string("windowSwitcher.action.saveLayout", "Layout")
        }
    }

    var systemImage: String {
        if let snapAction {
            return snapAction.symbolName
        }

        return switch self {
        case .focus:
            "arrow.up.forward.app"
        case .close:
            "xmark"
        case .minimizeOrRestore:
            "minus.rectangle"
        case .hideOrShowApp:
            "eye.slash"
        case .toggleFullscreen:
            "arrow.up.left.and.arrow.down.right"
        case .moveToCurrentDisplay:
            "display"
        case .undoLastWindowChange:
            "arrow.uturn.backward"
        case .saveWindowPosition:
            "rectangle.dashed"
        case .saveWindowLayout:
            "square.and.arrow.down"
        case .snapLeftHalf, .snapRightHalf, .snapTopHalf, .snapBottomHalf,
             .snapTopLeftQuarter, .snapTopRightQuarter, .snapBottomLeftQuarter,
             .snapBottomRightQuarter, .snapLeftThird, .snapCenterThird,
             .snapRightThird, .snapLeftTwoThirds, .snapRightTwoThirds,
             .snapTopThird, .snapMiddleThird, .snapBottomThird,
             .snapTopTwoThirds, .snapBottomTwoThirds, .snapCenter,
             .snapGrow, .snapShrink, .snapMaximize, .snapAlmostMaximize, .snapMaximizeWidth,
             .snapMaximizeHeight, .snapNextDisplay, .snapPreviousDisplay,
             .snapCycleHalves, .snapCycleThirds, .snapCycleVerticalThirds,
             .snapCycleTwoThirds, .snapCycleQuarters:
            "rectangle"
        }
    }

}
