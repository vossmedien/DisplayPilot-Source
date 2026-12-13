import CoreGraphics
import Foundation

enum WindowSwitcherWindowPresentationPolicy {
    static let minimumSwitchableWidth: CGFloat = 120
    static let minimumSwitchableHeight: CGFloat = 80

    static func includes(frame: CGRect?) -> Bool {
        guard let frame else {
            return false
        }

        return frame.width >= minimumSwitchableWidth &&
            frame.height >= minimumSwitchableHeight
    }

    static func normalizedTitle(_ title: String) -> String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.caseInsensitiveCompare("window") == .orderedSame {
            return ""
        }
        return trimmed
    }
}
