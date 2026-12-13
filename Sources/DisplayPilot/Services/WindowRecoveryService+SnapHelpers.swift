import AppKit
import Foundation

extension WindowRecoveryService {
    static func adjacentDisplayFrame(
        currentFrame: CGRect,
        screens: [NSScreen],
        currentScreen: NSScreen?,
        offset: Int
    ) -> CGRect? {
        guard let currentScreen else {
            return nil
        }

        let sortedScreens = screens.sorted { lhs, rhs in
            if lhs.frame.minX != rhs.frame.minX {
                return lhs.frame.minX < rhs.frame.minX
            }
            return lhs.frame.minY < rhs.frame.minY
        }
        guard let index = sortedScreens.firstIndex(of: currentScreen), !sortedScreens.isEmpty else {
            return nil
        }

        let targetIndex = (index + offset + sortedScreens.count) % sortedScreens.count
        let normalized = normalizedFrame(currentFrame, in: currentScreen.visibleFrame)
        return denormalizedFrame(normalized, in: sortedScreens[targetIndex].visibleFrame)
    }

    static func frameDistance(_ lhs: CGRect, _ rhs: CGRect, visibleFrame: CGRect) -> CGFloat {
        let width = max(visibleFrame.width, 1)
        let height = max(visibleFrame.height, 1)
        return abs(lhs.minX - rhs.minX) / width +
            abs(lhs.minY - rhs.minY) / height +
            abs(lhs.width - rhs.width) / width +
            abs(lhs.height - rhs.height) / height
    }

    static func applySnapSpacing(_ spacing: Double, to frame: CGRect, action: WindowSnapAction) -> CGRect {
        guard action != .nextDisplay,
              action != .previousDisplay,
              action != .maximize,
              action != .grow,
              action != .shrink
        else {
            return frame
        }

        let spacing = CGFloat(min(max(spacing, 0), WindowManagementSettings.maximumSnapSpacing))
        guard spacing > 0 else {
            return frame
        }

        let maxInset = min((frame.width - 120) / 2, (frame.height - 90) / 2)
        let inset = min(spacing, max(0, maxInset))
        return inset > 0 ? frame.insetBy(dx: inset, dy: inset) : frame
    }
}
