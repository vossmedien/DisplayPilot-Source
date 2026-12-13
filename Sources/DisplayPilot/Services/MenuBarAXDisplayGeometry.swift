import AppKit
import CoreGraphics
import Foundation

struct MenuBarAXDisplayGeometry: Sendable {
    let id: String
    let bounds: CGRect

    static func current() -> [MenuBarAXDisplayGeometry] {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else {
            return []
        }
        var displayIDs = Array(repeating: CGDirectDisplayID(), count: Int(count))
        guard CGGetOnlineDisplayList(count, &displayIDs, &count) == .success else {
            return []
        }

        return displayIDs.prefix(Int(count)).compactMap { displayID in
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
                  let id = CFUUIDCreateString(nil, uuid) as String?
            else {
                return nil
            }
            return MenuBarAXDisplayGeometry(id: id, bounds: CGDisplayBounds(displayID))
        }
    }
}

extension Array where Element == MenuBarAXDisplayGeometry {
    func bestDisplayID(for frame: CGRect) -> String? {
        self.max { lhs, rhs in
            lhs.bounds.intersectionArea(with: frame) < rhs.bounds.intersectionArea(with: frame)
        }?.id
    }
}

private extension CGRect {
    func intersectionArea(with other: CGRect) -> CGFloat {
        let result = intersection(other)
        return result.isNull || result.isEmpty ? 0 : result.width * result.height
    }
}
