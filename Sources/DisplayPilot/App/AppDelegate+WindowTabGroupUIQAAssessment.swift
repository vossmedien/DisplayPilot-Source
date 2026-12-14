import AppKit
import ApplicationServices
import CoreGraphics
import Foundation

extension AppDelegate {
    func windowTabGroupStateAssessment(
        _ group: WindowTabGroup?,
        expectedSelectedFrame: CGRect?
    ) -> WindowTabGroupUIQAStateAssessment {
        let memberStates = group.map(windowTabGroupMemberStates) ?? []
        let selectedState = memberStates.first { $0.memberID == group?.selectedMemberID }
        let allMembersUnminimized = !memberStates.isEmpty && memberStates.allSatisfy {
            $0.isMinimized == false
        }
        let selectedOccupiesContainerSlot = expectedSelectedFrame.map { expectedFrame in
            selectedState?.frame.map {
                WindowRecoveryService.framesMatch(
                    $0.cgRect,
                    expectedFrame,
                    tolerance: 6
                )
            } == true && selectedState?.isParked == false
        } == true
        let inactiveMembersParked = !memberStates.isEmpty && memberStates.allSatisfy { state in
            state.memberID == selectedState?.memberID || state.isParked == true
        }
        let materiallyVisibleMemberCount = memberStates.filter { $0.isParked == false }.count
        let selectedIsFrontmost = selectedState?.zOrderIndex.map { selectedIndex in
            memberStates.allSatisfy { state in
                state.memberID == selectedState?.memberID ||
                    state.zOrderIndex.map { selectedIndex < $0 } ?? true
            }
        } == true
        return WindowTabGroupUIQAStateAssessment(
            members: memberStates,
            selectedState: selectedState,
            allMembersUnminimized: allMembersUnminimized,
            selectedOccupiesContainerSlot: selectedOccupiesContainerSlot,
            inactiveMembersParked: inactiveMembersParked,
            materiallyVisibleMemberCount: materiallyVisibleMemberCount,
            selectedIsFrontmost: selectedIsFrontmost
        )
    }

    func windowTabStripIsAttached(
        selectedFrame: CGRect?,
        presentation: WindowTabGroupPresentation?,
        actualFrame: CGRect?
    ) -> Bool {
        guard let selectedFrame, let presentation, let actualFrame else { return false }
        let screen = WindowRecoveryService.bestScreen(for: selectedFrame) ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? selectedFrame
        let expectedFrame = WindowTabStripLayout.panelFrame(
            attachedTo: selectedFrame,
            presentation: presentation,
            within: visibleFrame
        )
        return WindowRecoveryService.framesMatch(
            actualFrame,
            expectedFrame,
            tolerance: 1
        )
    }

    func writeWindowTabUIQAReceipt<Receipt: Encodable>(
        _ receipt: Receipt,
        named filename: String,
        mode: DisplayPilotUIQAMode
    ) {
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(receipt).write(
                to: mode.rootDirectory.appendingPathComponent(filename),
                options: .atomic
            )
        } catch {
            logger.error("Internal window-tab UI QA receipt failed without sensitive details")
        }
    }

    func windowTabGroupMemberStates(
        _ group: WindowTabGroup
    ) -> [WindowTabGroupUIQAMemberState] {
        let displayFrames = NSScreen.screens.map(\.frame)
        let orderedWindowIDs = (CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]])?.compactMap { rawWindow in
            (rawWindow[kCGWindowNumber as String] as? NSNumber)?.uint32Value
        } ?? []
        return group.members.map { member in
            guard let live = container.windowTabGroupStore.windowService.resolve(member) else {
                return WindowTabGroupUIQAMemberState(
                    memberID: member.id,
                    windowID: nil,
                    axWindowNumber: nil,
                    elementWindowID: nil,
                    isMinimized: nil,
                    frame: nil,
                    visibleArea: nil,
                    isParked: nil,
                    zOrderIndex: nil
                )
            }
            var rawMinimized: CFTypeRef?
            let minimized = AXUIElementCopyAttributeValue(
                live.window,
                kAXMinimizedAttribute as CFString,
                &rawMinimized
            ) == .success ? rawMinimized as? Bool : nil
            let visibleArea = WindowTabGroupHideoutPlanner.visibleArea(
                of: live.frame,
                on: displayFrames
            )
            return WindowTabGroupUIQAMemberState(
                memberID: member.id,
                windowID: live.target.windowID,
                axWindowNumber: AXWindowHelpers.integer(
                    live.window,
                    attribute: "AXWindowNumber"
                ),
                elementWindowID: AXWindowIdentifierResolver.elementWindowID(
                    for: live.window
                ),
                isMinimized: minimized,
                frame: CodableRect(live.frame),
                visibleArea: Double(visibleArea),
                isParked: WindowTabGroupHideoutPlanner.isMateriallyHidden(
                    live.frame,
                    on: displayFrames
                ),
                zOrderIndex: orderedWindowIDs.firstIndex(of: live.target.windowID)
            )
        }
    }
}

