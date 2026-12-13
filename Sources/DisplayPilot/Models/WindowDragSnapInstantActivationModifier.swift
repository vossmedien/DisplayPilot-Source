import CoreGraphics
import Foundation

/// Optional primary modifier that bypasses the normal drag-to-edge dwell.
///
/// This is deliberately separate from the tab-group drag modifier: `.disabled`
/// means that only the dwell can activate snapping, whereas tab groups use
/// `.none` to mean that no modifier is required.
enum WindowDragSnapInstantActivationModifier: String, CaseIterable, Codable, Sendable {
    case disabled
    case command
    case option
    case shift
    case control

    var displaySymbol: String {
        switch self {
        case .disabled:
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
        case .disabled:
            return false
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
