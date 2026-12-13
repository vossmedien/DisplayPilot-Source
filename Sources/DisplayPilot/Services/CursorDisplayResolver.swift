import AppKit
import CoreGraphics

@MainActor
protocol CursorDisplayResolving {
    func displayIDUnderCursor() -> UInt32?
}

@MainActor
struct CursorDisplayResolver: CursorDisplayResolving {
    func displayIDUnderCursor() -> UInt32? {
        guard let cursorLocation = CGEvent(source: nil)?.location else {
            return nil
        }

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

        let matchingDisplayIDs = Array(displayIDs.prefix(Int(displayCount)))
        let builtInDisplayIDs = Set(matchingDisplayIDs.filter { CGDisplayIsBuiltin($0) != 0 })
        let activeDisplayIDs = Set(matchingDisplayIDs.filter { CGDisplayIsActive($0) != 0 })
        return Self.preferredDisplayID(
            from: matchingDisplayIDs,
            builtInDisplayIDs: builtInDisplayIDs,
            activeDisplayIDs: activeDisplayIDs
        )
    }

    nonisolated static func preferredDisplayID(
        from matchingDisplayIDs: [UInt32],
        builtInDisplayIDs: Set<UInt32>,
        activeDisplayIDs: Set<UInt32>
    ) -> UInt32? {
        if let builtInDisplayID = matchingDisplayIDs.first(where: builtInDisplayIDs.contains) {
            return builtInDisplayID
        }

        return matchingDisplayIDs.first(where: activeDisplayIDs.contains)
            ?? matchingDisplayIDs.first
    }
}
