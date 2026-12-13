import AppKit
import CryptoKit
import Foundation

extension WindowRecoveryService {
    nonisolated static func stableTitleHash(_ title: String) -> String {
        SHA256.hash(data: Data(title.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    nonisolated static func normalizedFrame(_ frame: CGRect, in visibleFrame: CGRect) -> CodableRect {
        guard visibleFrame.width > 0, visibleFrame.height > 0 else {
            return CodableRect(frame)
        }

        return CodableRect(
            x: (frame.minX - visibleFrame.minX) / visibleFrame.width,
            y: (frame.minY - visibleFrame.minY) / visibleFrame.height,
            width: frame.width / visibleFrame.width,
            height: frame.height / visibleFrame.height
        )
    }

    nonisolated static func denormalizedFrame(_ normalizedFrame: CodableRect, in visibleFrame: CGRect) -> CGRect {
        let width = min(max(normalizedFrame.width * visibleFrame.width, 120), visibleFrame.width)
        let height = min(max(normalizedFrame.height * visibleFrame.height, 90), visibleFrame.height)
        let x = visibleFrame.minX + normalizedFrame.x * visibleFrame.width
        let y = visibleFrame.minY + normalizedFrame.y * visibleFrame.height
        return CGRect(
            x: min(max(x, visibleFrame.minX), visibleFrame.maxX - width),
            y: min(max(y, visibleFrame.minY), visibleFrame.maxY - height),
            width: width,
            height: height
        )
    }

    nonisolated static func moveFrame(
        currentFrame: CGRect,
        fromVisibleFrame: CGRect,
        toVisibleFrame: CGRect
    ) -> CGRect {
        let normalized = normalizedFrame(currentFrame, in: fromVisibleFrame)
        return denormalizedFrame(normalized, in: toVisibleFrame)
    }

    static func snapFrame(for action: WindowSnapAction, currentFrame: CGRect, screens: [NSScreen]) -> CGRect? {
        guard let currentScreen = bestScreen(for: currentFrame, screens: screens) ?? screens.first else {
            return nil
        }

        let visible = currentScreen.visibleFrame
        return snapFrame(for: action, currentFrame: currentFrame, visibleFrame: visible, screens: screens, currentScreen: currentScreen)
    }

    static func snapFrame(
        for action: WindowSnapAction,
        currentFrame: CGRect,
        screens: [NSScreen],
        snapSpacing: Double
    ) -> CGRect? {
        guard let currentScreen = bestScreen(for: currentFrame, screens: screens) ?? screens.first else {
            return nil
        }

        let visible = currentScreen.visibleFrame
        let frame = snapFrame(for: action, currentFrame: currentFrame, visibleFrame: visible, screens: screens, currentScreen: currentScreen)
        return frame.map { applySnapSpacing(snapSpacing, to: $0, action: action) }
    }

    static func snapFrame(
        for action: WindowSnapAction,
        currentFrame: CGRect,
        visibleFrame visible: CGRect
    ) -> CGRect? {
        snapFrame(for: action, currentFrame: currentFrame, visibleFrame: visible, screens: [], currentScreen: nil)
    }

    static func snapFrame(
        for action: WindowSnapAction,
        currentFrame: CGRect,
        visibleFrame visible: CGRect,
        snapSpacing: Double
    ) -> CGRect? {
        let frame = snapFrame(for: action, currentFrame: currentFrame, visibleFrame: visible)
        return frame.map { applySnapSpacing(snapSpacing, to: $0, action: action) }
    }

    func shouldRecover(_ frame: CGRect, visibleFrame: CGRect) -> Bool {
        Self.shouldRecover(frame, visibleFrames: [visibleFrame])
    }

    nonisolated static func shouldRecover(_ frame: CGRect, visibleFrames: [CGRect]) -> Bool {
        guard !frame.isNull, !frame.isEmpty else {
            return false
        }

        guard !visibleFrames.isEmpty else {
            return true
        }

        let visibleArea = visibleFrames.reduce(CGFloat(0)) { total, visibleFrame in
            let intersection = frame.intersection(visibleFrame)
            guard !intersection.isNull, !intersection.isEmpty else {
                return total
            }

            return total + intersection.width * intersection.height
        }
        let fullArea = frame.width * frame.height

        return visibleArea < max(1, fullArea * 0.65)
    }

    static func snapFrame(
        for action: WindowSnapAction,
        currentFrame: CGRect,
        visibleFrame visible: CGRect,
        screens: [NSScreen],
        currentScreen: NSScreen?
    ) -> CGRect? {
        switch action {
        case .leftHalf:
            return CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height)
        case .rightHalf:
            return CGRect(x: visible.midX, y: visible.minY, width: visible.width / 2, height: visible.height)
        case .topHalf:
            return CGRect(x: visible.minX, y: visible.midY, width: visible.width, height: visible.height / 2)
        case .bottomHalf:
            return CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: visible.height / 2)
        case .topLeftQuarter:
            return CGRect(x: visible.minX, y: visible.midY, width: visible.width / 2, height: visible.height / 2)
        case .topRightQuarter:
            return CGRect(x: visible.midX, y: visible.midY, width: visible.width / 2, height: visible.height / 2)
        case .bottomLeftQuarter:
            return CGRect(x: visible.minX, y: visible.minY, width: visible.width / 2, height: visible.height / 2)
        case .bottomRightQuarter:
            return CGRect(x: visible.midX, y: visible.minY, width: visible.width / 2, height: visible.height / 2)
        case .leftThird:
            return CGRect(x: visible.minX, y: visible.minY, width: visible.width / 3, height: visible.height)
        case .centerThird:
            return CGRect(x: visible.minX + visible.width / 3, y: visible.minY, width: visible.width / 3, height: visible.height)
        case .rightThird:
            return CGRect(x: visible.minX + visible.width * 2 / 3, y: visible.minY, width: visible.width / 3, height: visible.height)
        case .leftTwoThirds:
            return CGRect(x: visible.minX, y: visible.minY, width: visible.width * 2 / 3, height: visible.height)
        case .rightTwoThirds:
            return CGRect(x: visible.minX + visible.width / 3, y: visible.minY, width: visible.width * 2 / 3, height: visible.height)
        case .topThird:
            return CGRect(x: visible.minX, y: visible.minY + visible.height * 2 / 3, width: visible.width, height: visible.height / 3)
        case .middleThird:
            return CGRect(x: visible.minX, y: visible.minY + visible.height / 3, width: visible.width, height: visible.height / 3)
        case .bottomThird:
            return CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: visible.height / 3)
        case .topTwoThirds:
            return CGRect(x: visible.minX, y: visible.minY + visible.height / 3, width: visible.width, height: visible.height * 2 / 3)
        case .bottomTwoThirds:
            return CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: visible.height * 2 / 3)
        case .center:
            let width = min(max(currentFrame.width, visible.width * 0.45), visible.width * 0.82)
            let height = min(max(currentFrame.height, visible.height * 0.45), visible.height * 0.82)
            return CGRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
        case .grow:
            return resizedFrame(currentFrame: currentFrame, visibleFrame: visible, scale: 1.125)
        case .shrink:
            return resizedFrame(currentFrame: currentFrame, visibleFrame: visible, scale: 0.875)
        case .maximize:
            return visible
        case .almostMaximize:
            let width = min(max(visible.width * 0.92, min(visible.width, 120)), visible.width)
            let height = min(max(visible.height * 0.92, min(visible.height, 90)), visible.height)
            return CGRect(x: visible.midX - width / 2, y: visible.midY - height / 2, width: width, height: height)
        case .maximizeWidth:
            let height = min(max(currentFrame.height, min(visible.height, 90)), visible.height)
            let y = min(max(currentFrame.minY, visible.minY), visible.maxY - height)
            return CGRect(x: visible.minX, y: y, width: visible.width, height: height)
        case .maximizeHeight:
            let width = min(max(currentFrame.width, min(visible.width, 120)), visible.width)
            let x = min(max(currentFrame.minX, visible.minX), visible.maxX - width)
            return CGRect(x: x, y: visible.minY, width: width, height: visible.height)
        case .nextDisplay:
            return adjacentDisplayFrame(
                currentFrame: currentFrame,
                screens: screens,
                currentScreen: currentScreen,
                offset: 1
            )
        case .previousDisplay:
            return adjacentDisplayFrame(
                currentFrame: currentFrame,
                screens: screens,
                currentScreen: currentScreen,
                offset: -1
            )
        case .cycleHalves, .cycleThirds, .cycleVerticalThirds, .cycleTwoThirds, .cycleQuarters:
            return cycleFrame(
                for: action,
                currentFrame: currentFrame,
                visibleFrame: visible,
                screens: screens,
                currentScreen: currentScreen
            )
        }
    }

}
