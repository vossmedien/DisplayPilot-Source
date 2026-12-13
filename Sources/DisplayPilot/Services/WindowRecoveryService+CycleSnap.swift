import AppKit
import Foundation

extension WindowRecoveryService {
    static func cycleFrame(
        for action: WindowSnapAction,
        currentFrame: CGRect,
        visibleFrame: CGRect,
        screens: [NSScreen],
        currentScreen: NSScreen?
    ) -> CGRect? {
        guard let actions = cycleActions(for: action) else {
            return nil
        }

        return cycleFrame(
            actions: actions,
            currentFrame: currentFrame,
            visibleFrame: visibleFrame,
            screens: screens,
            currentScreen: currentScreen
        )
    }

    static func cycleFrame(
        actions: [WindowSnapAction],
        currentFrame: CGRect,
        visibleFrame visible: CGRect,
        screens: [NSScreen],
        currentScreen: NSScreen?
    ) -> CGRect? {
        let frames = actions.compactMap { action in
            snapFrame(
                for: action,
                currentFrame: currentFrame,
                visibleFrame: visible,
                screens: screens,
                currentScreen: currentScreen
            )
        }
        guard !frames.isEmpty else {
            return nil
        }

        let nearestIndex = frames.indices.min { lhs, rhs in
            frameDistance(currentFrame, frames[lhs], visibleFrame: visible) <
                frameDistance(currentFrame, frames[rhs], visibleFrame: visible)
        } ?? frames.startIndex
        let nextIndex = frames.index(after: nearestIndex) == frames.endIndex
            ? frames.startIndex
            : frames.index(after: nearestIndex)
        return frames[nextIndex]
    }

    private static func cycleActions(for action: WindowSnapAction) -> [WindowSnapAction]? {
        switch action {
        case .cycleHalves:
            [.leftHalf, .rightHalf, .topHalf, .bottomHalf]
        case .cycleThirds:
            [.leftThird, .centerThird, .rightThird]
        case .cycleVerticalThirds:
            [.topThird, .middleThird, .bottomThird]
        case .cycleTwoThirds:
            [.leftTwoThirds, .rightTwoThirds, .topTwoThirds, .bottomTwoThirds]
        case .cycleQuarters:
            [.topLeftQuarter, .topRightQuarter, .bottomRightQuarter, .bottomLeftQuarter]
        default:
            nil
        }
    }
}
