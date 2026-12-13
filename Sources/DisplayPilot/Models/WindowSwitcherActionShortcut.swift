import CoreGraphics
import Foundation

struct WindowSwitcherActionShortcut: Equatable, Sendable {
    let keyCode: UInt32
    let displayTitle: String
    var requiresShift = false

    func matches(keyCode: UInt32, flags: CGEventFlags) -> Bool {
        self.keyCode == keyCode &&
            flags.contains(.maskCommand) &&
            flags.contains(.maskShift) == requiresShift
    }
}

extension WindowSwitcherAction {
    var snapAction: WindowSnapAction? {
        switch self {
        case .snapLeftHalf:
            .leftHalf
        case .snapRightHalf:
            .rightHalf
        case .snapTopHalf:
            .topHalf
        case .snapBottomHalf:
            .bottomHalf
        case .snapTopLeftQuarter:
            .topLeftQuarter
        case .snapTopRightQuarter:
            .topRightQuarter
        case .snapBottomLeftQuarter:
            .bottomLeftQuarter
        case .snapBottomRightQuarter:
            .bottomRightQuarter
        case .snapLeftThird:
            .leftThird
        case .snapCenterThird:
            .centerThird
        case .snapRightThird:
            .rightThird
        case .snapLeftTwoThirds:
            .leftTwoThirds
        case .snapRightTwoThirds:
            .rightTwoThirds
        case .snapTopThird:
            .topThird
        case .snapMiddleThird:
            .middleThird
        case .snapBottomThird:
            .bottomThird
        case .snapTopTwoThirds:
            .topTwoThirds
        case .snapBottomTwoThirds:
            .bottomTwoThirds
        case .snapCenter:
            .center
        case .snapGrow:
            .grow
        case .snapShrink:
            .shrink
        case .snapMaximize:
            .maximize
        case .snapAlmostMaximize:
            .almostMaximize
        case .snapMaximizeWidth:
            .maximizeWidth
        case .snapMaximizeHeight:
            .maximizeHeight
        case .snapNextDisplay:
            .nextDisplay
        case .snapPreviousDisplay:
            .previousDisplay
        case .snapCycleHalves:
            .cycleHalves
        case .snapCycleThirds:
            .cycleThirds
        case .snapCycleVerticalThirds:
            .cycleVerticalThirds
        case .snapCycleTwoThirds:
            .cycleTwoThirds
        case .snapCycleQuarters:
            .cycleQuarters
        default:
            nil
        }
    }
}

extension WindowSwitcherAction {
    var keyboardShortcutDisplayTitle: String? {
        switch self {
        case .focus:
            "↩"
        default:
            commandShortcut?.displayTitle
        }
    }

    var helpWithShortcut: String {
        guard let shortcut = keyboardShortcutDisplayTitle else {
            return help
        }

        return L10n.format("windowSwitcher.action.helpWithShortcut", "%@ Tastatur: %@", help, shortcut)
    }

    var menuTitle: String {
        guard let shortcut = keyboardShortcutDisplayTitle else {
            return title
        }

        return "\(title)  \(shortcut)"
    }

    static func commandAction(matchingKeyCode keyCode: UInt32, flags: CGEventFlags) -> WindowSwitcherAction? {
        allCases.first { action in
            action.commandShortcut?.matches(keyCode: keyCode, flags: flags) == true
        }
    }

    private var commandShortcut: WindowSwitcherActionShortcut? {
        switch self {
        case .focus:
            nil
        case .close:
            WindowSwitcherActionShortcut(keyCode: 13, displayTitle: "⌘W")
        case .minimizeOrRestore:
            WindowSwitcherActionShortcut(keyCode: 46, displayTitle: "⌘M")
        case .hideOrShowApp:
            nil
        case .toggleFullscreen:
            WindowSwitcherActionShortcut(keyCode: 3, displayTitle: "⌘F")
        case .moveToCurrentDisplay:
            WindowSwitcherActionShortcut(keyCode: 2, displayTitle: "⌘D")
        case .snapLeftHalf:
            WindowSwitcherActionShortcut(keyCode: 123, displayTitle: "⌘←")
        case .snapRightHalf:
            WindowSwitcherActionShortcut(keyCode: 124, displayTitle: "⌘→")
        case .snapTopHalf:
            WindowSwitcherActionShortcut(keyCode: 126, displayTitle: "⌘↑")
        case .snapBottomHalf:
            WindowSwitcherActionShortcut(keyCode: 125, displayTitle: "⌘↓")
        case .snapTopLeftQuarter:
            WindowSwitcherActionShortcut(keyCode: 26, displayTitle: "⌘7")
        case .snapTopRightQuarter:
            WindowSwitcherActionShortcut(keyCode: 25, displayTitle: "⌘9")
        case .snapBottomLeftQuarter:
            WindowSwitcherActionShortcut(keyCode: 18, displayTitle: "⌘1")
        case .snapBottomRightQuarter:
            WindowSwitcherActionShortcut(keyCode: 20, displayTitle: "⌘3")
        case .snapLeftThird:
            WindowSwitcherActionShortcut(keyCode: 18, displayTitle: "⌘⇧1", requiresShift: true)
        case .snapCenterThird:
            WindowSwitcherActionShortcut(keyCode: 19, displayTitle: "⌘⇧2", requiresShift: true)
        case .snapRightThird:
            WindowSwitcherActionShortcut(keyCode: 20, displayTitle: "⌘⇧3", requiresShift: true)
        case .snapLeftTwoThirds:
            WindowSwitcherActionShortcut(keyCode: 21, displayTitle: "⌘⇧4", requiresShift: true)
        case .snapRightTwoThirds:
            WindowSwitcherActionShortcut(keyCode: 22, displayTitle: "⌘⇧6", requiresShift: true)
        case .snapTopThird:
            WindowSwitcherActionShortcut(keyCode: 17, displayTitle: "⌘⇧T", requiresShift: true)
        case .snapMiddleThird:
            WindowSwitcherActionShortcut(keyCode: 16, displayTitle: "⌘⇧Y", requiresShift: true)
        case .snapBottomThird:
            WindowSwitcherActionShortcut(keyCode: 11, displayTitle: "⌘⇧B", requiresShift: true)
        case .snapTopTwoThirds:
            WindowSwitcherActionShortcut(keyCode: 15, displayTitle: "⌘⇧R", requiresShift: true)
        case .snapBottomTwoThirds:
            WindowSwitcherActionShortcut(keyCode: 9, displayTitle: "⌘⇧V", requiresShift: true)
        case .snapCenter:
            WindowSwitcherActionShortcut(keyCode: 23, displayTitle: "⌘5")
        case .snapGrow:
            WindowSwitcherActionShortcut(keyCode: 24, displayTitle: "⌘=")
        case .snapShrink:
            WindowSwitcherActionShortcut(keyCode: 27, displayTitle: "⌘-")
        case .snapMaximize:
            WindowSwitcherActionShortcut(keyCode: 3, displayTitle: "⌘⇧F", requiresShift: true)
        case .snapAlmostMaximize:
            WindowSwitcherActionShortcut(keyCode: 29, displayTitle: "⌘0")
        case .snapMaximizeWidth:
            WindowSwitcherActionShortcut(keyCode: 124, displayTitle: "⌘⇧→", requiresShift: true)
        case .snapMaximizeHeight:
            WindowSwitcherActionShortcut(keyCode: 126, displayTitle: "⌘⇧↑", requiresShift: true)
        case .snapNextDisplay:
            WindowSwitcherActionShortcut(keyCode: 45, displayTitle: "⌘N")
        case .snapPreviousDisplay:
            WindowSwitcherActionShortcut(keyCode: 45, displayTitle: "⌘⇧N", requiresShift: true)
        case .snapCycleHalves:
            WindowSwitcherActionShortcut(keyCode: 8, displayTitle: "⌘C")
        case .snapCycleThirds:
            WindowSwitcherActionShortcut(keyCode: 8, displayTitle: "⌘⇧C", requiresShift: true)
        case .snapCycleVerticalThirds:
            WindowSwitcherActionShortcut(keyCode: 13, displayTitle: "⌘⇧W", requiresShift: true)
        case .snapCycleTwoThirds:
            WindowSwitcherActionShortcut(keyCode: 7, displayTitle: "⌘⇧X", requiresShift: true)
        case .snapCycleQuarters:
            WindowSwitcherActionShortcut(keyCode: 7, displayTitle: "⌘X")
        case .undoLastWindowChange:
            WindowSwitcherActionShortcut(keyCode: 6, displayTitle: "⌘Z")
        case .saveWindowPosition:
            WindowSwitcherActionShortcut(keyCode: 1, displayTitle: "⌘⇧S", requiresShift: true)
        case .saveWindowLayout:
            WindowSwitcherActionShortcut(keyCode: 1, displayTitle: "⌘S")
        }
    }
}
