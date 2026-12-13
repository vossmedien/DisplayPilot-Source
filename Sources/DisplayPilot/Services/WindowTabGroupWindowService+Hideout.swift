import AppKit
import CoreGraphics
import Foundation

enum WindowTabGroupHideoutPlanner {
    static let maximumVisibleArea: CGFloat = 64
    static let maximumVisibleThickness: CGFloat = 2

    static func frame(
        windowSize: CGSize,
        visibleFrame: CGRect,
        displayFrames: [CGRect]
    ) -> CGRect? {
        guard windowSize.width > 0,
              windowSize.height > 0,
              visibleFrame.width > 0,
              visibleFrame.height > 0
        else { return nil }

        let left = visibleFrame.minX + 1 - windowSize.width
        let right = visibleFrame.maxX - 1
        let bottom = visibleFrame.minY + 1 - windowSize.height
        let top = visibleFrame.maxY - 1
        let candidates = [
            CGRect(origin: CGPoint(x: left, y: bottom), size: windowSize),
            CGRect(origin: CGPoint(x: right, y: bottom), size: windowSize),
            CGRect(origin: CGPoint(x: left, y: top), size: windowSize),
            CGRect(origin: CGPoint(x: right, y: top), size: windowSize)
        ]
        let frames = displayFrames.isEmpty ? [visibleFrame] : displayFrames
        return candidates.min { first, second in
            let firstArea = visibleArea(of: first, on: frames)
            let secondArea = visibleArea(of: second, on: frames)
            if firstArea != secondArea { return firstArea < secondArea }
            // Prefer a lower hideout when candidates are equally unobtrusive.
            // AppKit is less likely to clamp a foreign title bar back below the
            // menu bar from this direction.
            if first.minY != second.minY { return first.minY < second.minY }
            return first.minX < second.minX
        }
    }

    static func visibleArea(of frame: CGRect, on displays: [CGRect]) -> CGFloat {
        displays.reduce(0) { area, display in
            let intersection = frame.intersection(display)
            guard !intersection.isNull, !intersection.isEmpty else { return area }
            return area + intersection.width * intersection.height
        }
    }

    static func isMateriallyHidden(
        _ frame: CGRect,
        on displays: [CGRect]
    ) -> Bool {
        let intersections = displays.compactMap { display -> CGRect? in
            let intersection = frame.intersection(display)
            return intersection.isNull || intersection.isEmpty ? nil : intersection
        }
        let area = intersections.reduce(0) {
            $0 + $1.width * $1.height
        }
        return area <= maximumVisibleArea && intersections.allSatisfy {
            min($0.width, $0.height) <= maximumVisibleThickness
        }
    }
}

extension NativeWindowTabGroupWindowService {
    /// Returns a recoverable off-screen slot for an inactive group member.
    ///
    /// Public macOS APIs cannot embed another process' window in a real
    /// container and AppKit clamps foreign windows that are moved completely
    /// off screen. Keeping a single pixel at a free lower screen corner is the
    /// least intrusive, reversible representation of an inactive tab. The
    /// candidate with the smallest intersection across all attached displays is
    /// selected so horizontal and vertically staggered monitor arrangements do
    /// not expose a large part of the parked window on a neighbouring display.
    func hideoutFrame(
        for live: WindowTabGroupLiveWindow,
        near preferredFrame: CGRect
    ) -> CGRect? {
        let currentFrame = recoveryService.frame(
            of: live.window,
            relativeTo: live.frame
        ) ?? live.frame
        let size = currentFrame.size
        guard size.width > 0, size.height > 0 else { return nil }

        let screen = WindowRecoveryService.bestScreen(for: preferredFrame)
            ?? WindowRecoveryService.bestScreen(for: currentFrame)
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let visibleFrame = screen?.visibleFrame else { return nil }

        return WindowTabGroupHideoutPlanner.frame(
            windowSize: size,
            visibleFrame: visibleFrame,
            displayFrames: NSScreen.screens.map(\.frame)
        )
    }
}
