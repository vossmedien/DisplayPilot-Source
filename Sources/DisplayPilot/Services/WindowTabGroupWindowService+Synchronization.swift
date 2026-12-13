import AppKit
import ApplicationServices
import Foundation

@MainActor
extension NativeWindowTabGroupWindowService {
    func synchronize(_ group: WindowTabGroup) async throws -> WindowTabGroupActivationResult {
        guard let selected = group.members.first(where: { $0.id == group.selectedMemberID })
            ?? group.members.first
        else { throw WindowTabGroupWindowError.windowUnavailable }
        return try await transition(
            selected: selected,
            members: group.members,
            placement: group.placement,
            activatesApplication: false,
            restoresSpace: true
        )
    }

    func transition(
        selected member: WindowTabGroupMember,
        members: [WindowTabGroupMember],
        placement: WindowTabGroupPlacement?,
        activatesApplication: Bool,
        restoresSpace: Bool
    ) async throws -> WindowTabGroupActivationResult {
        guard hasAccessibilityPermission else { throw WindowTabGroupWindowError.accessibilityRequired }
        let cancellation = transactionCancellationRegistry.makeCancellation()
        try cancellation.checkCancellation()
        try Task.checkCancellation()
        var unavailableMemberIDs = Set<String>()
        var states: [WindowState] = []
        var seenIdentities = Set<String>()
        let validatesSpace = restoresSpace && placement?.spaceReference != nil
        for candidate in members {
            guard let live = resolve(candidate) else {
                unavailableMemberIDs.insert(candidate.id)
                continue
            }
            let identity = "\(live.target.processIdentifier):\(live.target.processGeneration):\(live.target.windowID)"
            guard seenIdentities.insert(identity).inserted else { continue }
            states.append(WindowState(
                member: candidate,
                live: live,
                wasMinimized: minimizedState(of: live.window) ?? false,
                originalFrame: recoveryService.frame(of: live.window) ?? live.frame,
                originalSpace: validatesSpace ? currentSpace(of: live.window) : nil
            ))
        }
        guard let selectedState = states.first(where: { $0.member.id == member.id })
            ?? states.first(where: { $0.member.matches(member) })
        else { throw WindowTabGroupWindowError.windowUnavailable }
        let live = selectedState.live
        guard let application = NSRunningApplication(processIdentifier: live.target.processIdentifier) else {
            throw WindowTabGroupWindowError.activationFailed
        }
        let desiredFrame = placement.flatMap { resolvedFrame($0, fallback: live.frame) } ?? live.frame
        var visibility = WindowTabGroupVisibilityResult(unavailableMemberIDs: unavailableMemberIDs)
        var transitionStage = "prepare"
        var completedTransaction: WindowTabGroupTransitionResult?

        do {
            if restoresSpace, let spaceReference = placement?.spaceReference {
                transitionStage = "restore-space"
                for state in states where state.originalSpace != spaceReference {
                    try cancellation.checkCancellation()
                    try Task.checkCancellation()
                    recordSpaceRestore(
                        restoreSpace(spaceReference, for: state.live.window),
                        in: &visibility
                    )
                    await Task.yield()
                    try cancellation.checkCancellation()
                    try Task.checkCancellation()
                }
            }

            transitionStage = "prepare-transaction"
            let displayFrames = NSScreen.screens.map(\.frame)
            let geometries = WindowDragSnapScreenGeometry.current()
            guard let destinationScreen = WindowRecoveryService.bestScreen(
                for: desiredFrame
            ) ?? NSScreen.main ?? NSScreen.screens.first else {
                throw WindowTabGroupWindowError.geometryRejected
            }
            guard let destinationGeometry = WindowTabGroupAXTransactionSupport.bestGeometry(
                for: destinationScreen.frame,
                in: geometries
            ) else { throw WindowTabGroupWindowError.geometryRejected }
            let entries = try states.map { state in
                let isSelected = state.member.id == selectedState.member.id
                let targetFrame: CGRect
                if isSelected {
                    targetFrame = desiredFrame
                } else {
                    guard let hideout = WindowTabGroupHideoutPlanner.frame(
                        windowSize: state.originalFrame.size,
                        visibleFrame: destinationScreen.visibleFrame,
                        displayFrames: displayFrames
                    ) else { throw WindowTabGroupWindowError.geometryRejected }
                    targetFrame = hideout
                }
                return WindowTabGroupTransitionRequest.Entry(
                    memberID: state.member.id,
                    window: state.live.window,
                    referenceFrame: state.originalFrame,
                    targetFrame: targetFrame,
                    destinationGeometry: destinationGeometry,
                    isSelected: isSelected,
                    wasMinimized: state.wasMinimized
                )
            }

            transitionStage = "background-transaction"
            let transaction = try await transitionExecutor.execute(
                WindowTabGroupTransitionRequest(
                    entries: entries,
                    geometries: geometries,
                    displayFrames: displayFrames
                ),
                cancellation: cancellation
            )
            completedTransaction = transaction
            try cancellation.checkCancellation()
            try Task.checkCancellation()

            transitionStage = "commit"
            for state in states {
                guard let frame = transaction.framesByMemberID[state.member.id]
                else { throw WindowTabGroupWindowError.geometryRejected }
                liveWindowByMemberID[state.member.id] = WindowTabGroupLiveWindow(
                    target: state.live.target,
                    window: state.live.window,
                    frame: frame,
                    slotIndex: state.live.slotIndex
                )
                visibility.affectedMemberIDs.insert(state.member.id)
            }
            guard let confirmed = transaction.framesByMemberID[selectedState.member.id],
                  WindowRecoveryService.framesMatch(
                      confirmed,
                      desiredFrame,
                      tolerance: 6
                  )
            else { throw WindowTabGroupWindowError.visibilityRejected }

            let refreshed = WindowTabGroupLiveWindow(
                target: live.target,
                window: live.window,
                frame: confirmed,
                slotIndex: live.slotIndex
            )
            transitionStage = "placement"
            guard let confirmedPlacement = placementForFrame(
                confirmed,
                preserving: placement?.spaceReference ?? currentSpace(of: live.window)
            ) else {
                throw WindowTabGroupWindowError.geometryRejected
            }

            runtimeIdentityByMemberID[member.id] = WindowTabGroupRuntimeIdentity(refreshed.target)
            var persistedPlacement = confirmedPlacement
            if visibility.unresolvedSpaces > 0 {
                persistedPlacement.spaceReference = placement?.spaceReference
            }
            if activatesApplication {
                let stackWindows = states.map { state in
                    WindowTabGroupLiveWindow(
                        target: state.live.target,
                        window: state.live.window,
                        frame: transaction.framesByMemberID[state.member.id]
                            ?? state.originalFrame,
                        slotIndex: state.live.slotIndex
                    )
                }
                scheduleFocus(
                    refreshed,
                    application: application,
                    stackWindows: stackWindows
                )
            }
            return WindowTabGroupActivationResult(
                target: refreshed.target,
                appliedFrame: confirmed,
                placement: persistedPlacement,
                visibility: visibility
            )
        } catch {
            DisplayPilotLog.windows.error(
                "Window tab group transition rolled back stage=\(transitionStage, privacy: .public) error=\(String(describing: error), privacy: .public)"
            )
            // A successful worker can be revoked before this MainActor commits
            // its result. In that case explicitly restore its receipt. A worker
            // which threw already rolled itself back and has no receipt here.
            if let completedTransaction {
                await transitionExecutor.rollback(completedTransaction)
            }
            if validatesSpace {
                for state in states {
                    if let originalSpace = state.originalSpace {
                        _ = restoreSpace(originalSpace, for: state.live.window)
                    }
                }
            }
            for state in states {
                liveWindowByMemberID[state.member.id] = WindowTabGroupLiveWindow(
                    target: state.live.target,
                    window: state.live.window,
                    frame: state.originalFrame,
                    slotIndex: state.live.slotIndex
                )
            }
            throw error
        }
    }
}
