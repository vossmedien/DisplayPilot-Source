import AppKit
import ApplicationServices
import Foundation

@MainActor
final class NativeWindowTabGroupWindowService: WindowTabGroupWindowManaging {
    let recoveryService: WindowRecoveryService
    let permissionChecker: any PermissionChecking
    let selectionExecutor = WindowTabGroupSelectionExecutor()
    let transitionExecutor = WindowTabGroupTransitionExecutor()
    let visibilityExecutor = WindowTabGroupVisibilityExecutor()
    let focusExecutor = WindowTabGroupFocusExecutor()
    let closeExecutor = WindowTabGroupCloseExecutor()
    let transactionCancellationRegistry = WindowTabGroupAXTransactionCancellationRegistry()
    var focusTask: Task<Void, Never>?
    var focusGeneration: UInt64 = 0
    var onFocusOutcome: (@MainActor (WindowTabGroupFocusOutcome) -> Void)?
    var runtimeIdentityByMemberID: [String: WindowTabGroupRuntimeIdentity] = [:]
    var liveWindowByMemberID: [String: WindowTabGroupLiveWindow] = [:]

    init(
        recoveryService: WindowRecoveryService,
        permissionChecker: any PermissionChecking = SystemPermissionChecker()
    ) {
        self.recoveryService = recoveryService
        self.permissionChecker = permissionChecker
    }

    var hasAccessibilityPermission: Bool {
        permissionChecker.isAccessibilityTrusted(prompt: false)
    }

    func cancelPendingAXTransactions() {
        transactionCancellationRegistry.cancelAll()
        focusGeneration &+= 1
        focusTask?.cancel()
        focusTask = nil
    }

    func member(for target: WindowActionTarget) -> WindowTabGroupMember? {
        guard let resolved = WindowTargetResolver.revalidateStableIdentity(target) else { return nil }
        let windows = eligibleWindows(processIdentifier: target.processIdentifier)
        guard let slot = windows.firstIndex(where: { CFEqual($0, resolved.window) }) else { return nil }
        let refreshedTarget = resolved.target
        let titleHash = refreshedTarget.windowTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? nil
            : refreshedTarget.titleFingerprint
        let runtimeMemberHash = WindowRecoveryService.stableTitleHash(
            "\(refreshedTarget.bundleIdentifier)|\(refreshedTarget.processIdentifier)|" +
                "\(refreshedTarget.processGeneration)|\(refreshedTarget.windowID)"
        )
        let runtimeMemberID = "window-\(runtimeMemberHash.prefix(24))"
        let live = WindowTabGroupLiveWindow(
            target: refreshedTarget,
            window: resolved.window,
            frame: refreshedTarget.frameFingerprint,
            slotIndex: slot
        )
        guard let member = WindowTabGroupMember(
            id: String(runtimeMemberID),
            bundleIdentifier: refreshedTarget.bundleIdentifier,
            applicationName: refreshedTarget.applicationName,
            titleHash: titleHash,
            appWindowSlotIndex: slot,
            detachedPlacement: placement(for: live)
        ).normalized() else { return nil }
        runtimeIdentityByMemberID[member.id] = WindowTabGroupRuntimeIdentity(refreshedTarget)
        liveWindowByMemberID[member.id] = live
        return member
    }

    func cachedMember(
        for target: WindowActionTarget,
        in groups: [WindowTabGroup]
    ) -> WindowTabGroupMember? {
        groups.lazy.flatMap { $0.members }.first { member in
            runtimeIdentityByMemberID[member.id]?.matches(target) == true
        }
    }

    func hasRuntimeIdentity(_ member: WindowTabGroupMember) -> Bool {
        runtimeIdentityByMemberID[member.id] != nil
    }

    func isOnScreen(_ member: WindowTabGroupMember) -> Bool {
        guard let windowID = resolve(member)?.target.windowID else { return false }
        return WindowTabGroupWindowServerSnapshot.isOnScreen(windowID: windowID)
    }

    func focusedTarget() -> WindowActionTarget? {
        guard hasAccessibilityPermission,
              let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, WindowTargetResolver.interactionMessagingTimeout)
        var raw: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application,
            kAXFocusedWindowAttribute as CFString,
            &raw
        ) == .success,
              let window = AXTypeSafety.element(from: raw)
        else { return nil }
        return liveWindow(application: app, window: window, slot: 0)?.target
    }

    func resolve(_ member: WindowTabGroupMember) -> WindowTabGroupLiveWindow? {
        if let cached = validatedCachedWindow(for: member) {
            return cached
        }
        guard let matched = matchingWindow(
            for: member,
            among: liveWindows(bundleIdentifier: member.bundleIdentifier)
        ) else { return nil }
        runtimeIdentityByMemberID[member.id] = WindowTabGroupRuntimeIdentity(matched.target)
        liveWindowByMemberID[member.id] = matched
        return matched
    }

    func cachedDisplayTitle(for member: WindowTabGroupMember) -> String? {
        let title = liveWindowByMemberID[member.id]?.target.windowTitle
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : title
    }

    func validatedCachedWindow(
        for member: WindowTabGroupMember
    ) -> WindowTabGroupLiveWindow? {
        guard let cached = liveWindowByMemberID[member.id],
              let identity = runtimeIdentityByMemberID[member.id],
              identity.matches(cached.target),
              let application = NSRunningApplication(
                  processIdentifier: cached.target.processIdentifier
              ),
              WindowTargetResolver.normalized(application.bundleIdentifier) == member.bundleIdentifier
        else {
            liveWindowByMemberID.removeValue(forKey: member.id)
            return nil
        }

        let descriptor = WindowSwitcherProcessDescriptor(
            processIdentifier: application.processIdentifier,
            bundleIdentifier: application.bundleIdentifier,
            launchDate: application.launchDate
        )
        guard WindowSwitcherProcessGenerationRegistry.shared.matches(
            descriptor: descriptor,
            generation: cached.target.processGeneration
        ), let frame = recoveryService.frame(
            of: cached.window,
            relativeTo: cached.frame
        ),
              let refreshedTarget = WindowActionTarget(
                  windowID: cached.target.windowID,
                  processIdentifier: cached.target.processIdentifier,
                  bundleIdentifier: cached.target.bundleIdentifier,
                  processGeneration: cached.target.processGeneration,
                  frame: frame,
                  applicationName: cached.target.applicationName,
                  windowTitle: cached.target.windowTitle
              )
        else {
            liveWindowByMemberID.removeValue(forKey: member.id)
            runtimeIdentityByMemberID.removeValue(forKey: member.id)
            return nil
        }

        let refreshed = WindowTabGroupLiveWindow(
            target: refreshedTarget,
            window: cached.window,
            frame: frame,
            slotIndex: cached.slotIndex
        )
        liveWindowByMemberID[member.id] = refreshed
        return refreshed
    }
}
