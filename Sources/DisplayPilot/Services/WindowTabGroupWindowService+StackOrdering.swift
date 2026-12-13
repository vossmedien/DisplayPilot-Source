import CoreGraphics
import Foundation

extension NativeWindowTabGroupWindowService {
    /// AXFocusedWindow can lag behind WindowServer when an application raises
    /// another member through its own Window menu. Prefer the actual surface
    /// order so the selected tab, strip and persisted state stay in sync.
    func frontmostMember(in group: WindowTabGroup) -> WindowTabGroupMember? {
        var memberByWindowID: [CGWindowID: WindowTabGroupMember] = [:]
        for member in group.members {
            guard let windowID = resolve(member)?.target.windowID,
                  memberByWindowID[windowID] == nil
            else { continue }
            memberByWindowID[windowID] = member
        }
        guard !memberByWindowID.isEmpty else { return nil }
        return orderedOnScreenWindowIDs().lazy.compactMap { memberByWindowID[$0] }.first
    }

    private func orderedOnScreenWindowIDs() -> [CGWindowID] {
        guard let rawWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return [] }
        return rawWindows.compactMap { rawWindow in
            (rawWindow[kCGWindowNumber as String] as? NSNumber)?.uint32Value
        }
    }
}
