import AppKit
import Foundation

extension WindowRecoveryService {
    static func bestScreen(for frame: CGRect, screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        screens.max { lhs, rhs in
            intersectionArea(frame, lhs.visibleFrame) < intersectionArea(frame, rhs.visibleFrame)
        }
    }

    static func screen(matching displayID: String, screens: [NSScreen] = NSScreen.screens) -> NSScreen? {
        let normalizedID = displayID.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !normalizedID.isEmpty else {
            return nil
        }

        return screens.first { screen in
            guard let directID = screen.displayDirectID else {
                return false
            }

            let persistentID = screen.displayPersistentID?.lowercased()
            let identityID = persistentID.flatMap(DisplayIdentity.identity(forPersistentID:))?.id.lowercased()
            let keys = [
                String(directID),
                "display-\(directID)",
                persistentID,
                identityID
            ].compactMap(\.self)

            return keys.contains(normalizedID)
        }
    }

    func screen(forPersistentID persistentID: String?) -> NSScreen? {
        guard let persistentID else {
            return nil
        }

        return NSScreen.screens.first { $0.displayPersistentID == persistentID }
    }

    func targetScreen(for item: WindowLayoutItem) -> NSScreen? {
        switch item.restorationPolicy {
        case .restoreIfVisible:
            if let displayID = item.displayID {
                return screen(forPersistentID: displayID)
            }
            return NSScreen.main ?? NSScreen.screens.first
        case .restoreClosestDisplay:
            // A saved but disconnected monitor is reported, not silently replaced by the main screen.
            if let displayID = item.displayID {
                return screen(forPersistentID: displayID)
            }
            return NSScreen.main ?? NSScreen.screens.first
        case .skipIfMissing:
            guard let displayID = item.displayID else {
                return nil
            }
            return screen(forPersistentID: displayID)
        }
    }

    nonisolated private static func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        guard !intersection.isNull, !intersection.isEmpty else {
            return 0
        }

        return intersection.width * intersection.height
    }
}

extension NSScreen {
    var displayDirectID: UInt32? {
        guard let displayID = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }

        return displayID.uint32Value
    }

    var displayPersistentID: String? {
        guard let displayID = displayDirectID,
              let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
              let string = CFUUIDCreateString(nil, uuid)
        else {
            return nil
        }

        return string as String
    }
}
