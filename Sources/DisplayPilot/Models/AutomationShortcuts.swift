import Carbon.HIToolbox
import Foundation

extension AppHotKey {
    static let defaultAutomationRule = AppHotKey(
        keyCode: 11,
        modifiers: UInt32(controlKey | optionKey | cmdKey),
        keyLabel: "B"
    )

    private static let windowSnapModifiers = UInt32(controlKey | optionKey | cmdKey)
    private static let windowSnapShiftModifiers = UInt32(controlKey | optionKey | shiftKey | cmdKey)

    static let windowSnapLeftHalf = AppHotKey(keyCode: 123, modifiers: windowSnapModifiers, keyLabel: "←")
    static let windowSnapRightHalf = AppHotKey(keyCode: 124, modifiers: windowSnapModifiers, keyLabel: "→")
    static let windowSnapTopHalf = AppHotKey(keyCode: 126, modifiers: windowSnapModifiers, keyLabel: "↑")
    static let windowSnapBottomHalf = AppHotKey(keyCode: 125, modifiers: windowSnapModifiers, keyLabel: "↓")
    static let windowSnapTopLeftQuarter = AppHotKey(keyCode: 26, modifiers: windowSnapModifiers, keyLabel: "7")
    static let windowSnapTopRightQuarter = AppHotKey(keyCode: 25, modifiers: windowSnapModifiers, keyLabel: "9")
    static let windowSnapBottomLeftQuarter = AppHotKey(keyCode: 18, modifiers: windowSnapModifiers, keyLabel: "1")
    static let windowSnapBottomRightQuarter = AppHotKey(keyCode: 20, modifiers: windowSnapModifiers, keyLabel: "3")
    static let windowSnapLeftThird = AppHotKey(keyCode: 18, modifiers: windowSnapShiftModifiers, keyLabel: "1")
    static let windowSnapCenterThird = AppHotKey(keyCode: 19, modifiers: windowSnapShiftModifiers, keyLabel: "2")
    static let windowSnapRightThird = AppHotKey(keyCode: 20, modifiers: windowSnapShiftModifiers, keyLabel: "3")
    static let windowSnapLeftTwoThirds = AppHotKey(keyCode: 12, modifiers: windowSnapShiftModifiers, keyLabel: "Q")
    static let windowSnapRightTwoThirds = AppHotKey(keyCode: 14, modifiers: windowSnapShiftModifiers, keyLabel: "E")
    static let windowSnapTopThird = AppHotKey(keyCode: 17, modifiers: windowSnapShiftModifiers, keyLabel: "T")
    static let windowSnapMiddleThird = AppHotKey(keyCode: 16, modifiers: windowSnapShiftModifiers, keyLabel: "Y")
    static let windowSnapBottomThird = AppHotKey(keyCode: 11, modifiers: windowSnapShiftModifiers, keyLabel: "B")
    static let windowSnapTopTwoThirds = AppHotKey(keyCode: 15, modifiers: windowSnapShiftModifiers, keyLabel: "R")
    static let windowSnapBottomTwoThirds = AppHotKey(keyCode: 9, modifiers: windowSnapShiftModifiers, keyLabel: "V")
    static let windowSnapCenter = AppHotKey(keyCode: 23, modifiers: windowSnapModifiers, keyLabel: "5")
    static let windowSnapGrow = AppHotKey(keyCode: 24, modifiers: windowSnapModifiers, keyLabel: "=")
    static let windowSnapShrink = AppHotKey(keyCode: 27, modifiers: windowSnapModifiers, keyLabel: "-")
    static let windowSnapMaximize = AppHotKey(keyCode: 3, modifiers: windowSnapModifiers, keyLabel: "F")
    static let windowSnapAlmostMaximize = AppHotKey(keyCode: 29, modifiers: windowSnapModifiers, keyLabel: "0")
    static let windowSnapMaximizeWidth = AppHotKey(keyCode: 124, modifiers: windowSnapShiftModifiers, keyLabel: "→")
    static let windowSnapMaximizeHeight = AppHotKey(keyCode: 126, modifiers: windowSnapShiftModifiers, keyLabel: "↑")
    static let windowSnapNextDisplay = AppHotKey(keyCode: 45, modifiers: windowSnapModifiers, keyLabel: "N")
    static let windowSnapPreviousDisplay = AppHotKey(keyCode: 45, modifiers: windowSnapShiftModifiers, keyLabel: "N")
    static let windowUndoLastChange = AppHotKey(keyCode: 6, modifiers: windowSnapModifiers, keyLabel: "Z")
    static let windowSnapCycleHalves = AppHotKey(keyCode: 8, modifiers: windowSnapModifiers, keyLabel: "C")
    static let windowSnapCycleThirds = AppHotKey(keyCode: 8, modifiers: windowSnapShiftModifiers, keyLabel: "C")
    static let windowSnapCycleVerticalThirds = AppHotKey(keyCode: 13, modifiers: windowSnapShiftModifiers, keyLabel: "W")
    static let windowSnapCycleTwoThirds = AppHotKey(keyCode: 7, modifiers: windowSnapShiftModifiers, keyLabel: "X")
    static let windowSnapCycleQuarters = AppHotKey(keyCode: 7, modifiers: windowSnapModifiers, keyLabel: "X")

    static let customWindowSnapPresetCandidates: [AppHotKey] = [
        AppHotKey(keyCode: 21, modifiers: windowSnapShiftModifiers, keyLabel: "4"),
        AppHotKey(keyCode: 23, modifiers: windowSnapShiftModifiers, keyLabel: "5"),
        AppHotKey(keyCode: 22, modifiers: windowSnapShiftModifiers, keyLabel: "6"),
        AppHotKey(keyCode: 26, modifiers: windowSnapShiftModifiers, keyLabel: "7"),
        AppHotKey(keyCode: 28, modifiers: windowSnapShiftModifiers, keyLabel: "8"),
        AppHotKey(keyCode: 25, modifiers: windowSnapShiftModifiers, keyLabel: "9"),
        AppHotKey(keyCode: 29, modifiers: windowSnapShiftModifiers, keyLabel: "0"),
        AppHotKey(keyCode: 0, modifiers: windowSnapShiftModifiers, keyLabel: "A"),
        AppHotKey(keyCode: 1, modifiers: windowSnapShiftModifiers, keyLabel: "S"),
        AppHotKey(keyCode: 2, modifiers: windowSnapShiftModifiers, keyLabel: "D"),
        AppHotKey(keyCode: 3, modifiers: windowSnapShiftModifiers, keyLabel: "F")
    ]

    static let windowLayoutRestoreCandidates: [AppHotKey] = [
        AppHotKey(keyCode: 37, modifiers: windowSnapShiftModifiers, keyLabel: "L"),
        AppHotKey(keyCode: 5, modifiers: windowSnapShiftModifiers, keyLabel: "G"),
        AppHotKey(keyCode: 4, modifiers: windowSnapShiftModifiers, keyLabel: "H"),
        AppHotKey(keyCode: 38, modifiers: windowSnapShiftModifiers, keyLabel: "J"),
        AppHotKey(keyCode: 40, modifiers: windowSnapShiftModifiers, keyLabel: "K"),
        AppHotKey(keyCode: 35, modifiers: windowSnapShiftModifiers, keyLabel: "P"),
        AppHotKey(keyCode: 31, modifiers: windowSnapShiftModifiers, keyLabel: "O"),
        AppHotKey(keyCode: 34, modifiers: windowSnapShiftModifiers, keyLabel: "I")
    ]
}
