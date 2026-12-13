import AppKit
import ApplicationServices
import Foundation

@MainActor
extension NativeWindowTabGroupWindowService {
    func placement(for member: WindowTabGroupMember) -> WindowTabGroupPlacement? {
        guard let live = resolve(member) else { return nil }
        return placement(for: live)
    }

    func requestClose(_ member: WindowTabGroupMember) async throws {
        guard hasAccessibilityPermission else {
            throw WindowTabGroupWindowError.accessibilityRequired
        }
        guard let live = resolve(member) else {
            throw WindowTabGroupWindowError.windowUnavailable
        }
        let cancellation = transactionCancellationRegistry.makeCancellation()
        try cancellation.checkCancellation()
        try await closeExecutor.close(
            WindowTabGroupCloseRequest(window: live.window),
            cancellation: cancellation
        )
    }

    func activate(
        _ member: WindowTabGroupMember,
        in group: WindowTabGroup,
        placement: WindowTabGroupPlacement?
    ) async throws -> WindowTabGroupActivationResult {
        try await transition(
            selected: member,
            members: group.members,
            placement: placement ?? group.placement,
            activatesApplication: true,
            restoresSpace: true
        )
    }

    func activateSelection(
        _ member: WindowTabGroupMember,
        from previousMember: WindowTabGroupMember?,
        in group: WindowTabGroup
    ) async throws -> WindowTabGroupActivationResult {
        guard hasAccessibilityPermission else {
            throw WindowTabGroupWindowError.accessibilityRequired
        }
        let cancellation = transactionCancellationRegistry.makeCancellation()
        try cancellation.checkCancellation()
        try Task.checkCancellation()
        guard let selected = runtimeWindowForSelection(member),
              let application = NSRunningApplication(
                  processIdentifier: selected.target.processIdentifier
              )
        else { throw WindowTabGroupWindowError.windowUnavailable }

        if previousMember?.id == member.id {
            let frame = recoveryService.frame(
                of: selected.window,
                relativeTo: selected.frame
            ) ?? selected.frame
            guard let placement = placementForFrame(
                frame,
                preserving: group.placement?.spaceReference
            ) else { throw WindowTabGroupWindowError.geometryRejected }
            scheduleFocus(selected, application: application, stackWindows: [selected])
            return WindowTabGroupActivationResult(
                target: selected.target,
                appliedFrame: frame,
                placement: placement,
                visibility: WindowTabGroupVisibilityResult(
                    affectedMemberIDs: [member.id]
                )
            )
        }

        let outgoing: WindowTabGroupLiveWindow?
        if let previousMember {
            guard let live = runtimeWindowForSelection(previousMember) else {
                throw WindowTabGroupWindowError.windowUnavailable
            }
            outgoing = live
        } else {
            outgoing = nil
        }
        // A tab switch must preserve the container that is on screen at the
        // instant of the click. The persisted placement intentionally trails a
        // native move/resize until WindowServer has settled, so preferring it
        // here could snap a freshly moved stack back to its previous frame.
        // Read the outgoing (currently visible) member first and use the saved
        // placement only when there is no outgoing surface to hand over.
        let outgoingFrame = outgoing.map { live in
            recoveryService.frame(
                of: live.window,
                relativeTo: live.frame
            ) ?? live.frame
        }
        let persistedFrame = group.placement.flatMap {
            resolvedFrame($0, fallback: selected.frame)
        }
        let desiredFrame = WindowTabGroupSelectionFramePolicy.desiredFrame(
            outgoingFrame: outgoingFrame,
            persistedFrame: persistedFrame,
            selectedFrame: selected.frame
        )
        let geometries = WindowDragSnapScreenGeometry.current()
        guard let destinationGeometry = WindowTabGroupAXTransactionSupport.bestGeometry(
            for: desiredFrame,
            in: geometries
        ) else { throw WindowTabGroupWindowError.geometryRejected }
        let displayFrames = NSScreen.screens.map(\.frame)
        let outgoingHideout: CGRect? = outgoing.flatMap { live -> CGRect? in
            let size = outgoingFrame?.size ?? live.frame.size
            guard let visibleFrame = WindowRecoveryService.bestScreen(
                for: desiredFrame
            )?.visibleFrame else { return nil }
            return WindowTabGroupHideoutPlanner.frame(
                windowSize: size,
                visibleFrame: visibleFrame,
                displayFrames: displayFrames
            )
        }
        if outgoing != nil, outgoingHideout == nil {
            throw WindowTabGroupWindowError.geometryRejected
        }

        var completedTransaction: WindowTabGroupSelectionTransactionResult?
        do {
            let selectedReferenceFrame = recoveryService.frame(
                of: selected.window,
                relativeTo: selected.frame
            ) ?? selected.frame
            let transaction = try await selectionExecutor.execute(
                WindowTabGroupSelectionTransactionRequest(
                    selectedWindow: selected.window,
                    selectedReferenceFrame: selectedReferenceFrame,
                    selectedWasMinimized: minimizedState(of: selected.window) ?? false,
                    outgoingWindow: outgoing?.window,
                    outgoingReferenceFrame: outgoingFrame,
                    outgoingWasMinimized: outgoing.flatMap { minimizedState(of: $0.window) },
                    desiredFrame: desiredFrame,
                    outgoingHideoutFrame: outgoingHideout,
                    destinationGeometry: destinationGeometry,
                    geometries: geometries,
                    displayFrames: displayFrames
                ),
                cancellation: cancellation
            )
            completedTransaction = transaction
            try cancellation.checkCancellation()
            try Task.checkCancellation()

            let refreshedSelected = WindowTabGroupLiveWindow(
                target: selected.target,
                window: selected.window,
                frame: transaction.selectedFrame,
                slotIndex: selected.slotIndex
            )
            guard let placement = placementForFrame(
                transaction.selectedFrame,
                preserving: group.placement?.spaceReference
            ) else { throw WindowTabGroupWindowError.geometryRejected }
            try cancellation.checkCancellation()
            try Task.checkCancellation()

            liveWindowByMemberID[member.id] = refreshedSelected
            runtimeIdentityByMemberID[member.id] = WindowTabGroupRuntimeIdentity(selected.target)
            if let previousMember, let outgoing, let outgoingFrame = transaction.outgoingFrame {
                liveWindowByMemberID[previousMember.id] = WindowTabGroupLiveWindow(
                    target: outgoing.target,
                    window: outgoing.window,
                    frame: outgoingFrame,
                    slotIndex: outgoing.slotIndex
                )
            }
            var affectedMemberIDs: Set<String> = [member.id]
            if let previousMember { affectedMemberIDs.insert(previousMember.id) }
            scheduleFocus(
                refreshedSelected,
                application: application,
                stackWindows: [refreshedSelected] + (outgoing.map { [$0] } ?? [])
            )
            return WindowTabGroupActivationResult(
                target: selected.target,
                appliedFrame: transaction.selectedFrame,
                placement: placement,
                visibility: WindowTabGroupVisibilityResult(
                    affectedMemberIDs: affectedMemberIDs
                )
            )
        } catch {
            if let completedTransaction {
                await selectionExecutor.rollback(completedTransaction)
            }
            throw error
        }
    }
}
