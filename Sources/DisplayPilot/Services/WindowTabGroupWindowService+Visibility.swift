import AppKit
import ApplicationServices
import Foundation

@MainActor
extension NativeWindowTabGroupWindowService {
    func reveal(_ members: [WindowTabGroupMember]) async -> WindowTabGroupVisibilityResult {
        var result = WindowTabGroupVisibilityResult()
        guard hasAccessibilityPermission else {
            result.failedMemberIDs = Set(members.map(\.id))
            return result
        }
        let cancellation = transactionCancellationRegistry.makeCancellation()
        var completedReveal: WindowTabGroupRevealResult?

        var states: [WindowState] = []
        for member in members {
            guard let live = resolve(member) else {
                result.unavailableMemberIDs.insert(member.id)
                continue
            }
            states.append(WindowState(
                member: member,
                live: live,
                wasMinimized: minimizedState(of: live.window) ?? false,
                originalFrame: recoveryService.frame(of: live.window) ?? live.frame,
                originalSpace: currentSpace(of: live.window)
            ))
        }

        do {
            try cancellation.checkCancellation()
            try Task.checkCancellation()
            for state in states {
                if let spaceReference = state.member.detachedPlacement?.spaceReference,
                   state.originalSpace != spaceReference {
                    try cancellation.checkCancellation()
                    try Task.checkCancellation()
                    recordSpaceRestore(
                        restoreSpace(spaceReference, for: state.live.window),
                        in: &result
                    )
                    await Task.yield()
                    try cancellation.checkCancellation()
                    try Task.checkCancellation()
                }
            }
            let entries = states.map { state in
                WindowTabGroupRevealRequest.Entry(
                    memberID: state.member.id,
                    window: state.live.window,
                    originalFrame: state.originalFrame,
                    targetFrame: state.member.detachedPlacement.flatMap {
                        resolvedFrame($0, fallback: state.originalFrame)
                    },
                    wasMinimized: state.wasMinimized
                )
            }
            let reveal = try await visibilityExecutor.reveal(
                WindowTabGroupRevealRequest(
                    entries: entries,
                    geometries: WindowDragSnapScreenGeometry.current()
                ),
                cancellation: cancellation
            )
            completedReveal = reveal
            try cancellation.checkCancellation()
            try Task.checkCancellation()
            for state in states {
                guard let frame = reveal.framesByMemberID[state.member.id] else {
                    result.failedMemberIDs.insert(state.member.id)
                    continue
                }
                liveWindowByMemberID[state.member.id] = WindowTabGroupLiveWindow(
                    target: state.live.target,
                    window: state.live.window,
                    frame: frame,
                    slotIndex: state.live.slotIndex
                )
                result.affectedMemberIDs.insert(state.member.id)
            }
        } catch {
            if let completedReveal {
                await visibilityExecutor.rollback(completedReveal)
            }
            result.failedMemberIDs.formUnion(states.map(\.member.id))
            for state in states {
                if let originalSpace = state.originalSpace {
                    _ = restoreSpace(originalSpace, for: state.live.window)
                }
            }
        }
        return result
    }

    func placement(for live: WindowTabGroupLiveWindow) -> WindowTabGroupPlacement? {
        let frame = recoveryService.frame(of: live.window) ?? live.frame
        guard let screen = WindowRecoveryService.bestScreen(for: frame) else { return nil }
        return WindowTabGroupPlacement(
            normalizedFrame: WindowRecoveryService.normalizedFrame(frame, in: screen.visibleFrame),
            displayID: screen.displayPersistentID,
            spaceReference: recoveryService.windowSpaceController
                .windowID(for: live.window)
                .flatMap(recoveryService.windowSpaceController.spaceReference(for:))
        ).normalized()
    }
}
