import Combine
import CoreGraphics
import Foundation

@MainActor
extension WindowTabGroupStore {
    func hudState(for target: WindowActionTarget) -> WindowTabGroupHUDState {
        let runtimeEnabled = allowsRuntimeMutation
        guard let candidate = resolvedMember(for: target) else {
            return WindowTabGroupHUDState(
                isEnabled: runtimeEnabled,
                hasPendingMember: pendingMember != nil,
                isPendingTarget: false,
                pendingApplicationName: pendingMember?.displayName,
                containingGroup: nil,
                availableGroups: []
            )
        }
        let containing = group(containing: candidate)
        let available = groups.filter {
            $0.id != containing?.id &&
                $0.members.count < WindowManagementSettings.maximumWindowTabGroupMemberCount
        }
        return WindowTabGroupHUDState(
            isEnabled: runtimeEnabled,
            hasPendingMember: pendingMember != nil,
            isPendingTarget: pendingMember.map { isSameWindow($0, candidate) } == true,
            pendingApplicationName: pendingMember.map { isSameWindow($0, candidate) } == true
                ? nil
                : pendingMember?.displayName,
            containingGroup: containing,
            availableGroups: available
        )
    }

    func refreshActiveWindow() {
        // Focus decides which stack owns the active strip; every other
        // on-screen stack keeps a passive one.
        defer { refreshPassivePresentations() }
        if let selectionIntent {
            let intendedMemberIsFrontmost = group(withID: selectionIntent.groupID)
                .flatMap { windowService.frontmostMember(in: $0) }?.id ==
                selectionIntent.memberID
            if intendedMemberIsFrontmost ||
                CFAbsoluteTimeGetCurrent() >= selectionIntent.expiresAt {
                self.selectionIntent = nil
            } else {
                activeGroupID = selectionIntent.groupID
                refreshPresentation()
                return
            }
        }
        guard allowsRuntimeMutation else {
            activeGroupID = nil
            presentation = nil
            return
        }

        // App activation and AX focus notifications can arrive while a switch
        // transaction is still moving the incoming and outgoing windows. That
        // transient state must never tear down the strip: the transaction owns
        // the presentation until it either commits or rolls back.
        guard !isSwitching else { return }

        guard let target = windowService.focusedTarget(),
              let candidate = resolvedMember(for: target),
              let groupIndex = groups.firstIndex(where: {
                  $0.members.contains(where: { isSameWindow($0, candidate) })
              }),
              let focusedMember = groups[groupIndex].members.first(where: {
                  isSameWindow($0, candidate)
              })
        else {
            retainUnfocusedPresentation()
            return
        }
        let member = windowService.frontmostMember(in: groups[groupIndex]) ?? focusedMember
        if groups[groupIndex].selectedMemberID != member.id {
            _ = select(groupID: groups[groupIndex].id, memberID: member.id)
            return
        }
        activeGroupID = groups[groupIndex].id
        // Focus notifications describe z-order, not a user geometry commit.
        // Capturing the incoming window here allowed a late app readback to
        // redefine the shared slot after every tab switch. Actual AX move/resize
        // events are the sole runtime source for container-frame updates.
        refreshPresentation()
    }

    func captureActiveFrameIfStable() {
        guard allowsRuntimeMutation,
              !isSwitching,
              !isSynchronizingGeometry,
              settingsStore.settings.windowManagement.capturesManualWindowTabGroupFrame,
              let activeGroupID,
              let groupIndex = groups.firstIndex(where: { $0.id == activeGroupID }),
              let selected = groups[groupIndex].members.first(where: {
                  $0.id == groups[groupIndex].selectedMemberID
              })
        else { return }
        applyGeometryUpdate(
            selected: selected,
            groupIndex: groupIndex,
            mode: .settled,
            persists: true
        )
    }

    func activeSelectionMatchesGeometryEvent(
        processIdentifier: pid_t,
        windowID: CGWindowID?,
        observedWindow: WindowTabGroupObservedWindow
    ) -> Bool {
        guard allowsRuntimeMutation,
              !isSwitching,
              presentation?.selectedProcessIdentifier == processIdentifier
        else { return false }
        if let windowID {
            return presentation?.selectedWindowID == windowID
        }
        guard let group = activeGroup,
              let selected = group.members.first(where: {
                  $0.id == group.selectedMemberID
              }),
              let live = windowService.resolve(selected)
        else { return false }
        // AXWindowNumber is optional in real applications. Comparing the
        // observed AX element with the resolved selected element preserves
        // exact per-window routing without falling back to PID-only matching.
        return CFEqual(live.window, observedWindow.element)
    }

    func activeSelectionMatches(_ target: WindowActionTarget) -> Bool {
        allowsRuntimeMutation &&
            !isSwitching &&
            presentation?.selectedWindowID == target.windowID &&
            presentation?.selectedProcessIdentifier == target.processIdentifier
    }

    /// Focus moved to a window outside every stack. The last stack keeps its
    /// strip while its visible member is still on screen, so the tabs do not
    /// vanish merely because another window was clicked.
    func retainUnfocusedPresentation() {
        guard let group = activeGroup,
              let selected = group.members.first(where: { $0.id == group.selectedMemberID }),
              windowService.isOnScreen(selected)
        else {
            activeGroupID = nil
            presentation = nil
            return
        }
        refreshPresentation(isFocused: false)
    }

    func refreshPresentation(frameOverride: CGRect? = nil, isFocused: Bool = true) {
        if let frameOverride, let activeGroupID {
            recordContainerFrame(frameOverride, for: activeGroupID)
        }
        guard allowsRuntimeMutation, showsTabStrip,
              let group = activeGroup,
              let selected = group.members.first(where: { $0.id == group.selectedMemberID }),
              let live = windowService.resolve(selected)
        else {
            presentation = nil
            return
        }
        let frame = containerFrameByGroupID[group.id] ?? live.frame
        recordContainerFrame(frame, for: group.id)
        presentation = makePresentation(for: group, live: live, frame: frame, isFocused: isFocused)
        // A stack that just became active must not keep a passive twin.
        if passivePresentations.contains(where: { $0.groupID == group.id }) {
            refreshPassivePresentations()
        }
    }

    func presentationMembers(
        for group: WindowTabGroup
    ) -> [WindowTabGroupPresentation.Member] {
        let totals = Dictionary(grouping: group.members, by: \.bundleIdentifier)
            .mapValues(\.count)
        let liveTitles = Dictionary(uniqueKeysWithValues: group.members.compactMap { member in
            windowService.cachedDisplayTitle(for: member).map { (member.id, $0) }
        })
        let liveTitleTotals = Dictionary(grouping: liveTitles.values, by: {
            $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)
        }).mapValues(\.count)
        var ordinals: [String: Int] = [:]
        return group.members.map { member in
            let ordinal = (ordinals[member.bundleIdentifier] ?? 0) + 1
            ordinals[member.bundleIdentifier] = ordinal
            let fallbackTitle = L10n.format(
                    "windows.tabGroups.memberOrdinal",
                    "%@ %d",
                    member.displayName,
                    ordinal
                )
            let liveTitle = liveTitles[member.id]
            let normalizedLiveTitle = liveTitle?.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: .current
            )
            let title: String
            if totals[member.bundleIdentifier, default: 0] <= 1 {
                title = member.displayName
            } else if let liveTitle, let normalizedLiveTitle {
                title = liveTitleTotals[normalizedLiveTitle, default: 0] > 1
                    ? L10n.format(
                        "windows.tabGroups.memberOrdinal",
                        "%@ %d",
                        liveTitle,
                        ordinal
                    )
                    : liveTitle
            } else {
                title = fallbackTitle
            }
            return WindowTabGroupPresentation.Member(
                id: member.id,
                title: title,
                bundleIdentifier: member.bundleIdentifier,
                isSelected: member.id == group.selectedMemberID,
                isAvailable: availableMemberIDs.contains(member.id)
            )
        }
    }
}
