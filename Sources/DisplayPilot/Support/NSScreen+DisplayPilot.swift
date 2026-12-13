import AppKit
import CoreGraphics

extension NSScreen {
    var displayPilotDirectDisplayID: CGDirectDisplayID? {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }

        return number.uint32Value
    }

    var displayPilotPersistentID: String? {
        guard
            let displayID = displayPilotDirectDisplayID,
            let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
            let string = CFUUIDCreateString(nil, uuid)
        else {
            return nil
        }

        return string as String
    }

    static func displayPilotBestScreen(for frame: CGRect, screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        screens.max { lhs, rhs in
            displayPilotIntersectionArea(frame, lhs.visibleFrame) < displayPilotIntersectionArea(frame, rhs.visibleFrame)
        }
    }

    private static func displayPilotIntersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull, !intersection.isEmpty else {
            return 0
        }

        return intersection.width * intersection.height
    }
}
