import AppKit
import CoreGraphics

@MainActor
protocol CursorDisplayResolving {
    func displayIDUnderCursor() -> UInt32?
}

@MainActor
struct CursorDisplayResolver: CursorDisplayResolving {
    func displayIDUnderCursor() -> UInt32? {
        guard let cursorLocation = CGEvent(source: nil)?.location,
              let liveDisplays = Self.liveDisplays(at: cursorLocation)
        else {
            return nil
        }

        return Self.preferredDisplayID(
            from: liveDisplays.map(\.id),
            builtInDisplayIDs: Set(liveDisplays.filter(\.isBuiltIn).map(\.id)),
            activeDisplayIDs: Set(liveDisplays.filter(\.isActive).map(\.id))
        )
    }

    nonisolated static func liveDisplays(
        at cursorLocation: CGPoint
    ) -> [MediaKeyRoutingSnapshot.LiveDisplayMatch]? {
        var displayIDs = Array(repeating: CGDirectDisplayID(), count: 8)
        var displayCount: UInt32 = 0
        guard CGGetDisplaysWithPoint(
            cursorLocation,
            UInt32(displayIDs.count),
            &displayIDs,
            &displayCount
        ) == .success else {
            return nil
        }

        return displayIDs.prefix(Int(displayCount)).map { displayID in
            MediaKeyRoutingSnapshot.LiveDisplayMatch(
                id: displayID,
                isBuiltIn: CGDisplayIsBuiltin(displayID) != 0,
                isActive: CGDisplayIsActive(displayID) != 0
            )
        }
    }

    nonisolated static func preferredDisplayID(
        from matchingDisplayIDs: [UInt32],
        builtInDisplayIDs: Set<UInt32>,
        activeDisplayIDs: Set<UInt32>
    ) -> UInt32? {
        if let activeBuiltInID = matchingDisplayIDs.first(where: {
            activeDisplayIDs.contains($0) && builtInDisplayIDs.contains($0)
        }) {
            return activeBuiltInID
        }

        if let activeDisplayID = matchingDisplayIDs.first(where: activeDisplayIDs.contains) {
            return activeDisplayID
        }

        return matchingDisplayIDs.first(where: builtInDisplayIDs.contains)
            ?? matchingDisplayIDs.first
    }
}
