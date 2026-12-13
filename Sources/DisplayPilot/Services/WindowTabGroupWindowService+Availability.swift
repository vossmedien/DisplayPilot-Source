import AppKit
import ApplicationServices
import Foundation

extension NativeWindowTabGroupWindowService {
    func availableMemberIDs(in groups: [WindowTabGroup]) -> Set<String> {
        let members = groups.flatMap(\.members)
        let bundleIDs = Set(members.map(\.bundleIdentifier))
        let candidatesByBundleID = Dictionary(uniqueKeysWithValues: bundleIDs.map {
            ($0, liveWindows(bundleIdentifier: $0))
        })
        let memberIDs = Set(members.map(\.id))
        runtimeIdentityByMemberID = runtimeIdentityByMemberID.filter { memberIDs.contains($0.key) }
        liveWindowByMemberID = liveWindowByMemberID.filter { memberIDs.contains($0.key) }

        var availableMemberIDs = Set<String>()
        var assignedIdentities = Set<WindowTabGroupRuntimeIdentity>()
        func assign(_ member: WindowTabGroupMember, _ candidate: WindowTabGroupLiveWindow) {
            let identity = WindowTabGroupRuntimeIdentity(candidate.target)
            guard assignedIdentities.insert(identity).inserted else { return }
            runtimeIdentityByMemberID[member.id] = identity
            liveWindowByMemberID[member.id] = candidate
            availableMemberIDs.insert(member.id)
        }
        func unassignedCandidates(for member: WindowTabGroupMember) -> [WindowTabGroupLiveWindow] {
            (candidatesByBundleID[member.bundleIdentifier] ?? []).filter {
                !assignedIdentities.contains(WindowTabGroupRuntimeIdentity($0.target))
            }
        }

        // Keep exact identities first so repeated refreshes never reshuffle a live stack.
        for member in members {
            guard let identity = runtimeIdentityByMemberID[member.id],
                  let candidate = unassignedCandidates(for: member).first(where: {
                      identity.matches($0.target)
                  })
            else {
                runtimeIdentityByMemberID.removeValue(forKey: member.id)
                liveWindowByMemberID.removeValue(forKey: member.id)
                continue
            }
            assign(member, candidate)
        }

        // A unique title fingerprint is stronger than an AX slot, especially for browsers.
        for member in members where !availableMemberIDs.contains(member.id) {
            guard let titleHash = member.titleHash else { continue }
            let matches = unassignedCandidates(for: member).filter {
                $0.target.titleFingerprint == titleHash
            }
            if matches.count == 1 { assign(member, matches[0]) }
        }

        for member in members where !availableMemberIDs.contains(member.id) {
            guard let slot = member.appWindowSlotIndex,
                  let candidate = unassignedCandidates(for: member).first(where: {
                      $0.slotIndex == slot
                  })
            else { continue }
            assign(member, candidate)
        }

        // Resolve the remainder only when the assignment is one-to-one. This lets a
        // mutable Chrome title recover without ever binding two members to one window.
        for bundleID in bundleIDs {
            let remainingMembers = members.filter {
                $0.bundleIdentifier == bundleID && !availableMemberIDs.contains($0.id)
            }.sorted(by: memberSort)
            let remainingCandidates = (candidatesByBundleID[bundleID] ?? []).filter {
                !assignedIdentities.contains(WindowTabGroupRuntimeIdentity($0.target))
            }.sorted { $0.slotIndex < $1.slotIndex }
            guard !remainingMembers.isEmpty,
                  remainingMembers.count == remainingCandidates.count
            else { continue }
            for (member, candidate) in zip(remainingMembers, remainingCandidates) {
                assign(member, candidate)
            }
        }
        return availableMemberIDs
    }

    private func memberSort(_ first: WindowTabGroupMember, _ second: WindowTabGroupMember) -> Bool {
        let firstSlot = first.appWindowSlotIndex ?? Int.max
        let secondSlot = second.appWindowSlotIndex ?? Int.max
        return firstSlot == secondSlot ? first.id < second.id : firstSlot < secondSlot
    }

    func liveWindows(bundleIdentifier: String) -> [WindowTabGroupLiveWindow] {
        NSWorkspace.shared.runningApplications.filter {
            WindowTargetResolver.normalized($0.bundleIdentifier) == bundleIdentifier
        }.flatMap { application in
            eligibleWindows(processIdentifier: application.processIdentifier).enumerated().compactMap {
                liveWindow(application: application, window: $0.element, slot: $0.offset)
            }
        }
    }

    func matchingWindow(
        for member: WindowTabGroupMember,
        among candidates: [WindowTabGroupLiveWindow]
    ) -> WindowTabGroupLiveWindow? {
        if let runtimeIdentity = runtimeIdentityByMemberID[member.id],
           let match = candidates.first(where: { runtimeIdentity.matches($0.target) }) {
            return match
        }

        let identitiesOwnedByOtherMembers = Set(
            runtimeIdentityByMemberID.compactMap { memberID, identity in
                memberID == member.id ? nil : identity
            }
        )
        let unownedCandidates = candidates.filter {
            !identitiesOwnedByOtherMembers.contains(WindowTabGroupRuntimeIdentity($0.target))
        }

        let match: WindowTabGroupLiveWindow?
        if let hash = member.titleHash {
            let matches = unownedCandidates.filter { $0.target.titleFingerprint == hash }
            if matches.count == 1 {
                match = matches[0]
                runtimeIdentityByMemberID[member.id] = WindowTabGroupRuntimeIdentity(matches[0].target)
                return matches[0]
            }
            if let slot = member.appWindowSlotIndex,
               let exactMatch = matches.first(where: { $0.slotIndex == slot }) {
                runtimeIdentityByMemberID[member.id] = WindowTabGroupRuntimeIdentity(exactMatch.target)
                return exactMatch
            }
        }
        if let slot = member.appWindowSlotIndex {
            match = unownedCandidates.first(where: { $0.slotIndex == slot })
        } else {
            match = unownedCandidates.count == 1 ? unownedCandidates[0] : nil
        }
        if let match {
            runtimeIdentityByMemberID[member.id] = WindowTabGroupRuntimeIdentity(match.target)
        }
        return match
    }

    func eligibleWindows(processIdentifier: pid_t) -> [AXUIElement] {
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, WindowTargetResolver.interactionMessagingTimeout)
        return WindowTargetResolver.copyWindows(from: application).filter {
            WindowTabGroupWindowEligibility.includes($0) &&
                WindowTargetResolver.appKitFrame(of: $0) != nil
        }
    }

    func liveWindow(
        application: NSRunningApplication,
        window: AXUIElement,
        slot: Int
    ) -> WindowTabGroupLiveWindow? {
        guard WindowTabGroupWindowEligibility.includes(window),
              let bundleID = WindowTargetResolver.normalized(application.bundleIdentifier),
              let frame = WindowTargetResolver.appKitFrame(of: window),
              let windowID = WindowTargetResolver.focusedWindowID(
                  window,
                  processIdentifier: application.processIdentifier
              ) ?? recoveryService.windowSpaceController.windowID(for: window)
        else { return nil }
        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        guard let target = WindowActionTarget(
            windowID: windowID,
            processIdentifier: application.processIdentifier,
            bundleIdentifier: bundleID,
            processGeneration: WindowSwitcherProcessGenerationRegistry.shared.generation(for: descriptor),
            frame: frame,
            applicationName: application.localizedName ?? bundleID,
            windowTitle: AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute) ?? ""
        ) else { return nil }
        return WindowTabGroupLiveWindow(target: target, window: window, frame: frame, slotIndex: slot)
    }
}
