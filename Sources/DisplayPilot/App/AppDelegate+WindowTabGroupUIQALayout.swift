import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension AppDelegate {
    func performWindowTabLayoutRoundtripForUIQA(
        groupID: String,
        mode: DisplayPilotUIQAMode
    ) async {
        for _ in 0..<100 where !allowsSessionSensitiveActions {
            try? await Task.sleep(for: .milliseconds(20))
        }
        configureWindowTabGroups()
        await container.windowTabGroupStore.awaitPendingSynchronization()
        container.settingsStore.setPersistentChangesAllowed(true)

        let layoutStore = container.windowLayoutStore
        let tabGroupStore = container.windowTabGroupStore
        let previousSelectedSnapshotID = layoutStore.selectedSnapshotID
        let initialGroup = tabGroupStore.group(withID: groupID)
        let initialStates = initialGroup.map(windowTabGroupMemberStates) ?? []
        let initialSelectedFrame = initialStates.first {
            $0.memberID == initialGroup?.selectedMemberID
        }?.frame

        let snapshot = initialGroup == nil ? nil : layoutStore.captureNewLayout(
            named: "DisplayPilot UI QA Window Stack Roundtrip"
        )
        let capturedGroup = snapshot?.windowTabGroups.first(where: { $0.id == groupID })
        let deletionStarted = snapshot != nil &&
            capturedGroup != nil &&
            tabGroupStore.delete(groupID: groupID)
        let mutationSucceeded: Bool
        if deletionStarted {
            mutationSucceeded = await tabGroupStore.awaitPendingSelectionResult() == true
        } else {
            mutationSucceeded = false
        }
        let groupAbsentAfterMutation = tabGroupStore.group(withID: groupID) == nil

        let restoreSucceeded = snapshot.map { layoutStore.restore(snapshot: $0) } ?? false
        for _ in 0..<250 where layoutStore.isWorking {
            try? await Task.sleep(for: .milliseconds(20))
        }
        configureWindowTabGroups()
        await container.windowTabGroupStore.awaitPendingSynchronization()
        for _ in 0..<50 where tabGroupStore.group(withID: groupID) == nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        await Task.yield()

        let restoredGroup = tabGroupStore.group(withID: groupID)
        let assessment = windowTabGroupStateAssessment(
            restoredGroup,
            expectedSelectedFrame: initialSelectedFrame?.cgRect
        )
        let restoredSelectedFrame = assessment.selectedState?.frame
        let capturedMemberIDs = capturedGroup?.members.map(\.id).sorted() ?? []
        let restoredMemberIDs = restoredGroup?.members.map(\.id).sorted() ?? []
        let memberIDsRestored = !capturedMemberIDs.isEmpty &&
            capturedMemberIDs == restoredMemberIDs
        let selectedMemberRestored = capturedGroup?.selectedMemberID != nil &&
            capturedGroup?.selectedMemberID == restoredGroup?.selectedMemberID
        let containerFrameRestored = initialSelectedFrame.map { capturedFrame in
            restoredSelectedFrame.map {
                WindowRecoveryService.framesMatch(
                    capturedFrame.cgRect,
                    $0.cgRect,
                    tolerance: 6
                )
            } == true
        } == true
        let capturedPlacement = capturedGroup?.placement
        let restoredPlacement = restoredGroup?.placement
        let displayRestored = capturedPlacement?.displayID != nil &&
            capturedPlacement?.displayID == restoredPlacement?.displayID
        let capturedSpaceReferenceAvailable = capturedPlacement?.spaceReference != nil
        let spaceRestored = capturedSpaceReferenceAvailable &&
            capturedPlacement?.spaceReference == restoredPlacement?.spaceReference
        let hasPresentation = tabGroupStore.presentation?.groupID == groupID
        let tabStripFrame = windowTabGroupCoordinator?.tabStripFrame
        let tabStripVisible = windowTabGroupCoordinator?.isTabStripVisible == true
        let tabStripAttached = windowTabStripIsAttached(
            selectedFrame: restoredSelectedFrame?.cgRect,
            presentation: tabGroupStore.presentation,
            actualFrame: tabStripFrame
        )
        let restoredGroupPresent = restoredGroup != nil
        let succeeded = snapshot?.includesWindowTabGroups == true &&
            capturedGroup != nil &&
            mutationSucceeded &&
            groupAbsentAfterMutation &&
            restoreSucceeded &&
            restoredGroupPresent &&
            memberIDsRestored &&
            selectedMemberRestored &&
            containerFrameRestored &&
            displayRestored &&
            spaceRestored &&
            assessment.exactlyOneVisible &&
            tabGroupStore.activeGroupID == groupID &&
            hasPresentation &&
            tabStripVisible &&
            tabStripAttached
        let message = PrivacyRedactor.redactSensitiveText(
            layoutStore.lastError ?? layoutStore.lastMessage ?? ""
        )

        let receipt = WindowTabGroupLayoutUIQAReceipt(
            schemaVersion: 1,
            action: "captureDeleteRestore",
            groupID: groupID,
            succeeded: succeeded,
            message: message,
            snapshotID: snapshot?.id,
            capturedWindowCount: snapshot?.windows.count ?? 0,
            capturedGroupCount: snapshot?.windowTabGroups.count ?? 0,
            capturedIncludesWindowTabGroups: snapshot?.includesWindowTabGroups == true,
            mutationSucceeded: mutationSucceeded,
            groupAbsentAfterMutation: groupAbsentAfterMutation,
            restoreSucceeded: restoreSucceeded,
            restoredGroupPresent: restoredGroupPresent,
            memberIDsRestored: memberIDsRestored,
            selectedMemberRestored: selectedMemberRestored,
            containerFrameRestored: containerFrameRestored,
            displayRestored: displayRestored,
            spaceRestored: spaceRestored,
            capturedSpaceReferenceAvailable: capturedSpaceReferenceAvailable,
            capturedSelectedMemberID: capturedGroup?.selectedMemberID,
            restoredSelectedMemberID: restoredGroup?.selectedMemberID,
            capturedSelectedFrame: initialSelectedFrame,
            restoredSelectedFrame: restoredSelectedFrame,
            capturedPlacement: capturedPlacement,
            restoredPlacement: restoredPlacement,
            exactlyOneVisible: assessment.exactlyOneVisible,
            allMembersUnminimized: assessment.allMembersUnminimized,
            inactiveMembersParked: assessment.inactiveMembersParked,
            materiallyVisibleMemberCount: assessment.materiallyVisibleMemberCount,
            selectedIsFrontmost: assessment.selectedIsFrontmost,
            activeGroupID: tabGroupStore.activeGroupID,
            hasPresentation: hasPresentation,
            tabStripVisible: tabStripVisible,
            tabStripAttached: tabStripAttached,
            tabStripFrame: tabStripFrame.map(CodableRect.init),
            members: assessment.members
        )
        writeWindowTabUIQAReceipt(
            receipt,
            named: "window-tab-layout-roundtrip-v1.json",
            mode: mode
        )

        if let snapshot {
            layoutStore.selectSnapshot(snapshot.id)
            layoutStore.removeSelectedLayout()
            layoutStore.selectSnapshot(previousSelectedSnapshotID)
        }
        container.settingsStore.flushPendingPersistence()
        _ = container.settingsStore.defaults.synchronize()
    }
}
