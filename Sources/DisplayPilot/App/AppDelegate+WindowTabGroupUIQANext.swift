import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension AppDelegate {
    func performWindowTabNextForUIQA(
        groupID: String,
        mode: DisplayPilotUIQAMode
    ) async {
        for _ in 0..<100 where !allowsSessionSensitiveActions {
            try? await Task.sleep(for: .milliseconds(20))
        }
        configureWindowTabGroups()
        // A restored group is loaded synchronously, but its live AX member
        // availability is established by the startup synchronization task.
        // Await it before routing through normal command availability so a
        // real relaunch cannot report an otherwise visible group unavailable.
        await container.windowTabGroupStore.awaitPendingSynchronization()
        let result = await performActionAwaitingCompletion(
            .selectRelativeWindowTab(groupID: groupID, offset: 1)
        )
        let selectionCompleted = await container.windowTabGroupStore
            .awaitPendingSelectionResult() ?? result.succeeded
        try? await Task.sleep(for: .milliseconds(350))
        container.settingsStore.setPersistentChangesAllowed(true)
        container.settingsStore.flushPendingPersistence()
        _ = container.settingsStore.defaults.synchronize()

        let group = container.windowTabGroupStore.group(withID: groupID)
        let activation = container.windowTabGroupStore.lastActivationResult
        let expectedMemberIDs = Set(group?.members.map(\.id) ?? [])
        let visibility = activation?.visibility
        let transitionConfirmed = visibility?.affectedMemberIDs == expectedMemberIDs &&
            visibility?.unavailableMemberIDs.isEmpty == true &&
            visibility?.failedMemberIDs.isEmpty == true
        let assessment = windowTabGroupStateAssessment(
            group,
            expectedSelectedFrame: activation?.appliedFrame
        )
        let receipt = WindowTabGroupUIQAReceipt(
            schemaVersion: 5,
            action: "selectRelativeNext",
            groupID: groupID,
            succeeded: result.succeeded && selectionCompleted,
            message: PrivacyRedactor.redactSensitiveText(result.message),
            selectedMemberID: group?.selectedMemberID,
            selectedWindowID: activation?.target.windowID,
            exactlyOneVisible: result.succeeded && selectionCompleted &&
                transitionConfirmed &&
                assessment.members.count == expectedMemberIDs.count &&
                assessment.exactlyOneVisible,
            allMembersUnminimized: assessment.allMembersUnminimized,
            selectedOccupiesContainerSlot: assessment.selectedOccupiesContainerSlot,
            inactiveMembersParked: assessment.inactiveMembersParked,
            materiallyVisibleMemberCount: assessment.materiallyVisibleMemberCount,
            selectedIsFrontmost: assessment.selectedIsFrontmost,
            activeGroupID: container.windowTabGroupStore.activeGroupID,
            hasPresentation: container.windowTabGroupStore.presentation != nil,
            tabStripVisible: windowTabGroupCoordinator?.isTabStripVisible == true,
            tabStripTrackingGeometry: windowTabGroupCoordinator?.isTabStripTrackingGeometry == true,
            tabStripFrame: windowTabGroupCoordinator?.tabStripFrame.map(CodableRect.init),
            affectedMemberIDs: visibility?.affectedMemberIDs.sorted() ?? [],
            unavailableMemberIDs: visibility?.unavailableMemberIDs.sorted() ?? [],
            failedMemberIDs: visibility?.failedMemberIDs.sorted() ?? [],
            members: assessment.members
        )
        writeWindowTabUIQAReceipt(
            receipt,
            named: "window-tab-action-v1.json",
            mode: mode
        )
    }
}
