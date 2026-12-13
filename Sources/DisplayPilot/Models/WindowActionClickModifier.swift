import CoreGraphics
import Foundation

enum WindowActionClickModifier: String, CaseIterable, Codable, Sendable {
    case controlOption
    case command

    var displayTitle: String {
        switch self {
        case .controlOption:
            "⌃⌥"
        case .command:
            "⌘"
        }
    }

    var requiresConflictConfirmation: Bool {
        self == .command
    }

    func matches(_ flags: CGEventFlags) -> Bool {
        let hasControl = flags.contains(.maskControl)
        let hasOption = flags.contains(.maskAlternate)
        let hasCommand = flags.contains(.maskCommand)
        let hasShift = flags.contains(.maskShift)
        switch self {
        case .controlOption:
            return hasControl && hasOption && !hasCommand && !hasShift
        case .command:
            return hasCommand && !hasControl && !hasOption && !hasShift
        }
    }
}
