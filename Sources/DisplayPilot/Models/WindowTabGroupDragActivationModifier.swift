import CoreGraphics
import Foundation

enum WindowTabGroupDragActivationModifier: String, CaseIterable, Codable, Sendable {
    case none
    case command
    case option
    case shift
    case control

    var displaySymbol: String {
        switch self {
        case .none:
            ""
        case .command:
            "⌘"
        case .option:
            "⌥"
        case .shift:
            "⇧"
        case .control:
            "⌃"
        }
    }

    func matches(_ flags: CGEventFlags) -> Bool {
        let hasCommand = flags.contains(.maskCommand)
        let hasOption = flags.contains(.maskAlternate)
        let hasShift = flags.contains(.maskShift)
        let hasControl = flags.contains(.maskControl)

        switch self {
        case .none:
            return true
        case .command:
            return hasCommand && !hasOption && !hasShift && !hasControl
        case .option:
            return hasOption && !hasCommand && !hasShift && !hasControl
        case .shift:
            return hasShift && !hasCommand && !hasOption && !hasControl
        case .control:
            return hasControl && !hasCommand && !hasOption && !hasShift
        }
    }
}

extension WindowManagementSettings {
    var reservesCommandForWindowTabGroupDragging: Bool {
        isDragToEdgeSnapEnabled &&
            isWindowTabGroupsEnabled &&
            isWindowTabGroupDragMergeEnabled &&
            windowTabGroupDragActivationModifier == .command
    }

    var hasWindowTabGroupCommandDragConflict: Bool {
        keepsDragSnapOnStartDisplayWithModifier &&
            reservesCommandForWindowTabGroupDragging
    }

    var reservesCommandForDragSnapInstantActivation: Bool {
        isDragToEdgeSnapEnabled &&
            dragToEdgeInstantActivationModifier == .command
    }

    var reservesCommandForWindowDragging: Bool {
        reservesCommandForWindowTabGroupDragging ||
            reservesCommandForDragSnapInstantActivation
    }

    var hasDragSnapCommandDragConflict: Bool {
        keepsDragSnapOnStartDisplayWithModifier &&
            reservesCommandForDragSnapInstantActivation
    }

    var locksDragSnapToStartDisplay: Bool {
        isDragToEdgeSnapEnabled &&
            keepsDragSnapOnStartDisplayWithModifier &&
            !reservesCommandForWindowDragging
    }
}
