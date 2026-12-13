import AppKit
import ApplicationServices
import Foundation

extension NativeWindowTabGroupWindowService {
    func updateGeometry(
        of selected: WindowTabGroupMember,
        in group: WindowTabGroup,
        mode: WindowTabGroupGeometryUpdateMode
    ) -> WindowTabGroupGeometryUpdateResult? {
        guard hasAccessibilityPermission,
              let selectedWindow = resolve(selected)
        else { return nil }
        let sourceFrame = selectedWindow.frame
        if minimizedState(of: selectedWindow.window) != false {
            return nil
        }

        // Only the selected member owns the container slot. Inactive members
        // stay parked and must never receive follower writes during or after a
        // native drag. Settling merely persists the selected slot geometry.
        let refreshed = WindowTabGroupLiveWindow(
            target: selectedWindow.target,
            window: selectedWindow.window,
            frame: sourceFrame,
            slotIndex: selectedWindow.slotIndex
        )
        let placement = self.placement(for: refreshed) ?? group.placement
        guard let placement else { return nil }
        return WindowTabGroupGeometryUpdateResult(
            placement: placement,
            frame: sourceFrame,
            changedMemberCount: 0,
            failedMemberIDs: []
        )
    }

    func positionDetached(_ member: WindowTabGroupMember, near point: CGPoint) async -> Bool {
        guard hasAccessibilityPermission,
              let live = resolve(member)
        else { return false }
        let currentFrame = live.frame

        let screen = NSScreen.screens.first(where: {
            $0.frame.insetBy(dx: -2, dy: -2).contains(point)
        }) ?? WindowRecoveryService.bestScreen(for: currentFrame) ?? NSScreen.main
        guard let visibleFrame = screen?.visibleFrame else { return false }

        // A torn-off tab regains its own pre-stack size, bounded by the drop
        // display, and keeps its title bar under the pointer.
        let restoredSize = member.detachedPlacement
            .flatMap { resolvedFrame($0, fallback: currentFrame) }?.size
            ?? currentFrame.size
        let size = CGSize(
            width: min(restoredSize.width, visibleFrame.width),
            height: min(restoredSize.height, visibleFrame.height)
        )
        let preferredFrame = CGRect(
            x: point.x - min(96, size.width * 0.25),
            y: point.y - size.height + 14,
            width: size.width,
            height: size.height
        )
        let constrainedFrame = CGRect(
            origin: WindowRecoveryService.constrainedOrigin(
                for: preferredFrame,
                in: visibleFrame
            ),
            size: preferredFrame.size
        )
        let cancellation = transactionCancellationRegistry.makeCancellation()
        var completedResult: WindowTabGroupRevealResult?
        do {
            try cancellation.checkCancellation()
            try Task.checkCancellation()
            let result = try await visibilityExecutor.reveal(
                WindowTabGroupRevealRequest(
                    entries: [WindowTabGroupRevealRequest.Entry(
                        memberID: member.id,
                        window: live.window,
                        originalFrame: currentFrame,
                        targetFrame: constrainedFrame,
                        wasMinimized: minimizedState(of: live.window) ?? false
                    )],
                    geometries: WindowDragSnapScreenGeometry.current()
                ),
                cancellation: cancellation
            )
            completedResult = result
            try cancellation.checkCancellation()
            try Task.checkCancellation()
        } catch {
            if let completedResult {
                await visibilityExecutor.rollback(completedResult)
            }
            return false
        }
        guard let result = completedResult else { return false }
        guard let confirmedFrame = result.framesByMemberID[member.id] else {
            await visibilityExecutor.rollback(result)
            return false
        }
        liveWindowByMemberID[member.id] = WindowTabGroupLiveWindow(
            target: live.target,
            window: live.window,
            frame: confirmedFrame,
            slotIndex: live.slotIndex
        )

        if let application = NSRunningApplication(processIdentifier: live.target.processIdentifier) {
            scheduleFocus(
                WindowTabGroupLiveWindow(
                    target: live.target,
                    window: live.window,
                    frame: confirmedFrame,
                    slotIndex: live.slotIndex
                ),
                application: application,
                stackWindows: [live]
            )
        }
        return true
    }
}
