import Foundation

extension WindowSwitcherAction {
    var help: String {
        switch self {
        case .focus:
            L10n.string("windowSwitcher.action.focus.help", "Ausgewähltes Fenster aktivieren.")
        case .close:
            L10n.string("windowSwitcher.action.close.help", "Ausgewähltes Fenster schließen.")
        case .minimizeOrRestore:
            L10n.string("windowSwitcher.action.minimize.help", "Ausgewähltes Fenster minimieren oder wiederherstellen.")
        case .hideOrShowApp:
            L10n.string(
                "windowSwitcher.action.hideApp.help",
                "Fenster dieser App minimieren oder wiederherstellen; sie bleiben im Fensterwechsler sichtbar."
            )
        case .toggleFullscreen:
            L10n.string("windowSwitcher.action.fullscreen.help", "Vollbild für das ausgewählte Fenster umschalten.")
        case .moveToCurrentDisplay:
            L10n.string("windowSwitcher.action.currentDisplay.help", "Fenster auf das Display unter dem Cursor verschieben.")
        case .snapLeftHalf:
            L10n.string("windowSwitcher.action.snapLeftHalf.help", "Fenster in die linke Bildschirmhälfte setzen.")
        case .snapRightHalf:
            L10n.string("windowSwitcher.action.snapRightHalf.help", "Fenster in die rechte Bildschirmhälfte setzen.")
        case .snapTopHalf:
            L10n.string("windowSwitcher.action.snapTopHalf.help", "Fenster in die obere Bildschirmhälfte setzen.")
        case .snapBottomHalf:
            L10n.string("windowSwitcher.action.snapBottomHalf.help", "Fenster in die untere Bildschirmhälfte setzen.")
        case .snapTopLeftQuarter:
            L10n.string("windowSwitcher.action.snapTopLeftQuarter.help", "Fenster in das linke obere Viertel setzen.")
        case .snapTopRightQuarter:
            L10n.string("windowSwitcher.action.snapTopRightQuarter.help", "Fenster in das rechte obere Viertel setzen.")
        case .snapBottomLeftQuarter:
            L10n.string("windowSwitcher.action.snapBottomLeftQuarter.help", "Fenster in das linke untere Viertel setzen.")
        case .snapBottomRightQuarter:
            L10n.string("windowSwitcher.action.snapBottomRightQuarter.help", "Fenster in das rechte untere Viertel setzen.")
        case .snapLeftThird:
            L10n.string("windowSwitcher.action.snapLeftThird.help", "Fenster in das linke Bildschirmdrittel setzen.")
        case .snapCenterThird:
            L10n.string("windowSwitcher.action.snapCenterThird.help", "Fenster in das mittlere Bildschirmdrittel setzen.")
        case .snapRightThird:
            L10n.string("windowSwitcher.action.snapRightThird.help", "Fenster in das rechte Bildschirmdrittel setzen.")
        case .snapLeftTwoThirds:
            L10n.string("windowSwitcher.action.snapLeftTwoThirds.help", "Fenster über die linken zwei Bildschirmdrittel setzen.")
        case .snapRightTwoThirds:
            L10n.string("windowSwitcher.action.snapRightTwoThirds.help", "Fenster über die rechten zwei Bildschirmdrittel setzen.")
        case .snapTopThird:
            L10n.string("windowSwitcher.action.snapTopThird.help", "Fenster in das obere Bildschirmdrittel setzen.")
        case .snapMiddleThird:
            L10n.string("windowSwitcher.action.snapMiddleThird.help", "Fenster in das mittlere vertikale Bildschirmdrittel setzen.")
        case .snapBottomThird:
            L10n.string("windowSwitcher.action.snapBottomThird.help", "Fenster in das untere Bildschirmdrittel setzen.")
        case .snapTopTwoThirds:
            L10n.string("windowSwitcher.action.snapTopTwoThirds.help", "Fenster über die oberen zwei Bildschirmdrittel setzen.")
        case .snapBottomTwoThirds:
            L10n.string("windowSwitcher.action.snapBottomTwoThirds.help", "Fenster über die unteren zwei Bildschirmdrittel setzen.")
        case .snapCenter:
            L10n.string("windowSwitcher.action.snapCenter.help", "Fenster auf dem aktuellen Display zentrieren.")
        case .snapGrow:
            L10n.string("windowSwitcher.action.snapGrow.help", "Fenster um eine Stufe vergrößern und im sichtbaren Displaybereich halten.")
        case .snapShrink:
            L10n.string("windowSwitcher.action.snapShrink.help", "Fenster um eine Stufe verkleinern und um die aktuelle Mitte halten.")
        case .snapMaximize:
            L10n.string(
                "windowSwitcher.action.snapMaximize.help",
                "Fenster auf den sichtbaren Bereich des aktuellen Displays maximieren."
            )
        case .snapAlmostMaximize:
            L10n.string(
                "windowSwitcher.action.snapAlmostMaximize.help",
                "Fenster groß, aber mit sichtbarem Rand auf dem aktuellen Display platzieren."
            )
        case .snapMaximizeWidth:
            L10n.string(
                "windowSwitcher.action.snapMaximizeWidth.help",
                "Fenster auf volle Breite ziehen und die aktuelle Höhe weitgehend behalten."
            )
        case .snapMaximizeHeight:
            L10n.string(
                "windowSwitcher.action.snapMaximizeHeight.help",
                "Fenster auf volle Höhe ziehen und die aktuelle Breite weitgehend behalten."
            )
        case .snapNextDisplay:
            L10n.string("windowSwitcher.action.snapNextDisplay.help", "Fenster auf das nächste Display verschieben.")
        case .snapPreviousDisplay:
            L10n.string("windowSwitcher.action.snapPreviousDisplay.help", "Fenster auf das vorherige Display verschieben.")
        case .snapCycleHalves:
            L10n.string(
                "windowSwitcher.action.snapCycleHalves.help",
                "Fenster durch linke, rechte, obere und untere Hälfte schalten."
            )
        case .snapCycleThirds:
            L10n.string(
                "windowSwitcher.action.snapCycleThirds.help",
                "Fenster durch linkes, mittleres und rechtes Drittel schalten."
            )
        case .snapCycleVerticalThirds:
            L10n.string(
                "windowSwitcher.action.snapCycleVerticalThirds.help",
                "Fenster durch oberes, mittleres und unteres Drittel schalten."
            )
        case .snapCycleTwoThirds:
            L10n.string(
                "windowSwitcher.action.snapCycleTwoThirds.help",
                "Fenster durch linke, rechte, obere und untere zwei Drittel schalten."
            )
        case .snapCycleQuarters:
            L10n.string("windowSwitcher.action.snapCycleQuarters.help", "Fenster durch die vier Bildschirmviertel schalten.")
        case .undoLastWindowChange:
            L10n.string(
                "windowSwitcher.action.undoWindowChange.help",
                "Letzte Fenster-Snap- oder Display-Wechsel-Aktion rückgängig machen."
            )
        case .saveWindowPosition:
            L10n.string("windowSwitcher.action.savePosition.help", "Position des ausgewählten Fensters als eigene Position speichern.")
        case .saveWindowLayout:
            L10n.string("windowSwitcher.action.saveLayout.help", "Aktuelle Fensterpositionen als Layout speichern.")
        }
    }
}
