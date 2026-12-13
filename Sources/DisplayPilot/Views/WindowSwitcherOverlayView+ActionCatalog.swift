import SwiftUI

extension WindowSwitcherOverlayView {
    func isActionAvailable(_ action: WindowSwitcherAction) -> Bool {
        state.settings.isActionEnabled(action) &&
            (!action.requiresWindowManagementAccess || state.allowsWindowManagementActions)
    }

    var layoutActions: [WindowSwitcherAction] {
        [.snapLeftHalf, .snapRightHalf]
    }

    var secondaryLayoutActions: [WindowSwitcherAction] {
        halfLayoutActions + quarterLayoutActions + thirdLayoutActions + utilityLayoutActions
    }

    var halfLayoutActions: [WindowSwitcherAction] {
        [.snapTopHalf, .snapBottomHalf]
    }

    var quarterLayoutActions: [WindowSwitcherAction] {
        [.snapTopLeftQuarter, .snapTopRightQuarter, .snapBottomLeftQuarter, .snapBottomRightQuarter]
    }

    var thirdLayoutActions: [WindowSwitcherAction] {
        [
            .snapLeftThird, .snapLeftTwoThirds, .snapCenterThird, .snapRightTwoThirds, .snapRightThird,
            .snapTopThird, .snapTopTwoThirds, .snapMiddleThird, .snapBottomTwoThirds, .snapBottomThird
        ]
    }

    var utilityLayoutActions: [WindowSwitcherAction] {
        [
            .snapCenter, .snapMaximize, .snapAlmostMaximize, .snapMaximizeWidth, .snapMaximizeHeight,
            .snapNextDisplay, .snapPreviousDisplay, .snapCycleHalves, .snapCycleThirds,
            .snapCycleVerticalThirds, .snapCycleTwoThirds, .snapCycleQuarters,
            .undoLastWindowChange, .saveWindowPosition, .saveWindowLayout
        ]
    }

    func updateActionHint(_ hint: WindowSwitcherActionHint?) {
        hoveredActionHint = hint
    }
}
