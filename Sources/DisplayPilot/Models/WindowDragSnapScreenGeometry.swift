import AppKit
import CoreGraphics
import Foundation

struct WindowDragSnapScreenGeometry: Equatable, Sendable {
    let visibleFrame: CGRect
    let appKitFrame: CGRect
    let quartzFrame: CGRect

    @MainActor
    static func current(screens: [NSScreen] = NSScreen.screens) -> [WindowDragSnapScreenGeometry] {
        screens.compactMap { screen in
            guard let displayID = screen.displayPilotDirectDisplayID else {
                return nil
            }

            return WindowDragSnapScreenGeometry(
                visibleFrame: screen.visibleFrame,
                appKitFrame: screen.frame,
                quartzFrame: CGDisplayBounds(displayID)
            )
        }
    }
}

enum WindowDragSnapCoordinateMapper {
    /// One global affine transform for the whole desktop.
    ///
    /// The previous per-display variant only converted points that lay inside a
    /// display. Outside every display (a gap in the arrangement, a 2 pt edge,
    /// stale geometry during a display change) it returned the raw Quartz point
    /// as if it were AppKit, which mixed both coordinate spaces and produced a
    /// jump of up to the main display height - exactly the discontinuity that
    /// made a drag across monitors look like a direction reversal.
    ///
    /// Every real display shares the same flip constant
    /// (`appKitFrame.maxY + quartzFrame.minY`) and the same horizontal offset,
    /// so one reference display converts the whole desktop continuously. This
    /// matches `ScreenCoordinateMapper` for the main display.
    static func appKitPoint(
        fromQuartz point: CGPoint,
        geometries: [WindowDragSnapScreenGeometry]
    ) -> CGPoint {
        guard let reference = referenceGeometry(in: geometries) else {
            return point
        }
        return CGPoint(
            x: point.x + reference.appKitFrame.minX - reference.quartzFrame.minX,
            y: reference.appKitFrame.maxY + reference.quartzFrame.minY - point.y
        )
    }

    static func quartzPoint(
        fromAppKit point: CGPoint,
        geometries: [WindowDragSnapScreenGeometry]
    ) -> CGPoint {
        guard let reference = referenceGeometry(in: geometries) else {
            return point
        }
        return CGPoint(
            x: point.x - reference.appKitFrame.minX + reference.quartzFrame.minX,
            y: reference.appKitFrame.maxY + reference.quartzFrame.minY - point.y
        )
    }

    /// The main display sits at the Quartz origin; otherwise any display can
    /// provide the shared constants.
    private static func referenceGeometry(
        in geometries: [WindowDragSnapScreenGeometry]
    ) -> WindowDragSnapScreenGeometry? {
        geometries.first { $0.quartzFrame.origin == .zero } ?? geometries.first
    }
}
