import CoreGraphics
import Foundation

extension WindowTabGroupStore {
    func makePresentation(
        for group: WindowTabGroup,
        live: WindowTabGroupLiveWindow,
        frame: CGRect,
        isFocused: Bool
    ) -> WindowTabGroupPresentation {
        let selectedTarget = WindowActionTarget(
            windowID: live.target.windowID,
            processIdentifier: live.target.processIdentifier,
            bundleIdentifier: live.target.bundleIdentifier,
            processGeneration: live.target.processGeneration,
            frame: frame,
            applicationName: live.target.applicationName,
            windowTitle: live.target.windowTitle
        )
        return WindowTabGroupPresentation(
            groupID: group.id,
            title: group.displayName,
            frame: frame,
            selectedWindowID: live.target.windowID,
            selectedProcessIdentifier: live.target.processIdentifier,
            selectedTarget: selectedTarget,
            members: presentationMembers(for: group),
            isFocused: isFocused
        )
    }

    /// Every stack other than the active one keeps its own strip while its
    /// visible member is on screen. These strips are passive chrome: they
    /// stay in their window's normal stacking and hand control to the active
    /// strip as soon as one of their tabs is used.
    func refreshPassivePresentations() {
        guard allowsRuntimeMutation, showsTabStrip else {
            if !passivePresentations.isEmpty { passivePresentations = [] }
            return
        }
        let result = groups.compactMap { group -> WindowTabGroupPresentation? in
            guard group.id != activeGroupID,
                  let selected = group.members.first(where: { $0.id == group.selectedMemberID }),
                  windowService.isOnScreen(selected),
                  let live = windowService.resolve(selected)
            else { return nil }
            let frame = containerFrameByGroupID[group.id] ?? live.frame
            return makePresentation(for: group, live: live, frame: frame, isFocused: false)
        }
        if result != passivePresentations { passivePresentations = result }
    }
}
