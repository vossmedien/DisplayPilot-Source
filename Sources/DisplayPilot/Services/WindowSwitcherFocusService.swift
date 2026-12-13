import AppKit
import ApplicationServices
import Foundation

@MainActor
final class WindowSwitcherFocusService: WindowFocusing {
    private let permissionChecker: PermissionChecking
    private let windowManager: WindowManaging

    init(
        permissionChecker: PermissionChecking = SystemPermissionChecker(),
        windowManager: WindowManaging = WindowRecoveryService.shared
    ) {
        self.permissionChecker = permissionChecker
        self.windowManager = windowManager
    }

    func focus(_ item: WindowSwitcherItem) throws {
        _ = try activateApplication(for: item, promptsForPermission: true)
        WindowSwitcherAXFocusResolver.raiseWindow(for: item)
    }

    func focusForSwitching(_ item: WindowSwitcherItem) throws {
        _ = try activateApplication(for: item, promptsForPermission: false)
        Task.detached(priority: .userInitiated) {
            let startedAt = ContinuousClock.now
            WindowSwitcherAXFocusResolver.raiseWindow(for: item)
            let elapsed = startedAt.duration(to: .now)
            if elapsed > .milliseconds(150) {
                WindowSwitcherPerformanceTracer.slowPath(
                    "Window switcher AX refinement exceeded 150 ms: \(String(describing: elapsed))"
                )
            }
        }
    }

    func perform(_ action: WindowSwitcherAction, on item: WindowSwitcherItem) throws {
        if let snapAction = action.snapAction {
            try snap(item, action: snapAction)
            return
        }

        switch action {
        case .focus:
            try focus(item)
        case .close:
            try pressButton(kAXCloseButtonAttribute, item: item)
        case .minimizeOrRestore:
            try minimizeOrRestore(item)
        case .hideOrShowApp:
            throw WindowSwitcherServiceError.actionUnavailable
        case .toggleFullscreen:
            try toggleFullscreen(item)
        case .moveToCurrentDisplay:
            try moveToCurrentDisplay(item)
        case .undoLastWindowChange:
            _ = try windowManager.undoLastFocusedWindowChange()
        case .saveWindowPosition, .saveWindowLayout:
            throw WindowSwitcherServiceError.actionUnavailable
        case .snapLeftHalf, .snapRightHalf, .snapTopHalf, .snapBottomHalf,
             .snapTopLeftQuarter, .snapTopRightQuarter, .snapBottomLeftQuarter,
             .snapBottomRightQuarter, .snapLeftThird, .snapCenterThird,
             .snapRightThird, .snapLeftTwoThirds, .snapRightTwoThirds,
             .snapTopThird, .snapMiddleThird, .snapBottomThird,
             .snapTopTwoThirds, .snapBottomTwoThirds, .snapCenter,
             .snapGrow, .snapShrink, .snapMaximize, .snapAlmostMaximize, .snapMaximizeWidth,
             .snapMaximizeHeight, .snapNextDisplay, .snapPreviousDisplay,
             .snapCycleHalves, .snapCycleThirds, .snapCycleVerticalThirds,
             .snapCycleTwoThirds, .snapCycleQuarters:
            throw WindowSwitcherServiceError.actionUnavailable
        }
    }

    func perform(_ preset: WindowSnapPreset, on item: WindowSwitcherItem) throws {
        try focus(item)
        _ = try windowManager.applyFocusedWindowSnapPreset(preset)
    }

    private func pressButton(_ attribute: String, item: WindowSwitcherItem) throws {
        guard permissionChecker.isAccessibilityTrusted(prompt: true) else {
            throw WindowSwitcherServiceError.accessibilityPermissionRequired
        }
        guard let window = WindowSwitcherAXFocusResolver.resolvedWindow(for: item)?.window else {
            throw WindowSwitcherServiceError.missingWindowReference
        }

        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(window, attribute as CFString, &value)
        guard result == .success,
              let button = AXTypeSafety.element(from: value)
        else {
            throw WindowSwitcherServiceError.actionUnavailable
        }

        AXUIElementPerformAction(button, kAXPressAction as CFString)
    }

    private func minimizeOrRestore(_ item: WindowSwitcherItem) throws {
        guard let window = WindowSwitcherAXFocusResolver.resolvedWindow(for: item)?.window else {
            throw WindowSwitcherServiceError.missingWindowReference
        }

        if item.isMinimized {
            AXWindowHelpers.setBool(false, element: window, attribute: kAXMinimizedAttribute)
            try focus(item)
        } else {
            AXWindowHelpers.setBool(true, element: window, attribute: kAXMinimizedAttribute)
        }
    }

    private func toggleFullscreen(_ item: WindowSwitcherItem) throws {
        guard let window = WindowSwitcherAXFocusResolver.resolvedWindow(for: item)?.window else {
            throw WindowSwitcherServiceError.missingWindowReference
        }

        let current = AXWindowHelpers.bool(window, attribute: "AXFullScreen")
        if !AXWindowHelpers.setBool(!current, element: window, attribute: "AXFullScreen") {
            try pressButton(kAXFullScreenButtonAttribute, item: item)
        }
    }

    private func moveToCurrentDisplay(_ item: WindowSwitcherItem) throws {
        try focus(item)
        let cursorRect = NSRect(x: NSEvent.mouseLocation.x, y: NSEvent.mouseLocation.y, width: 1, height: 1)
        if let displayID = NSScreen.displayPilotBestScreen(for: cursorRect)?.displayPilotPersistentID {
            _ = try windowManager.moveFocusedWindow(toDisplayID: displayID)
        }
    }

    private func snap(_ item: WindowSwitcherItem, action: WindowSnapAction) throws {
        try focus(item)
        _ = try windowManager.snapFocusedWindow(action)
    }

    private func activateApplication(
        for item: WindowSwitcherItem,
        promptsForPermission: Bool
    ) throws -> NSRunningApplication {
        guard permissionChecker.isAccessibilityTrusted(prompt: promptsForPermission) else {
            throw WindowSwitcherServiceError.accessibilityPermissionRequired
        }
        guard let application = NSRunningApplication(processIdentifier: item.processIdentifier) else {
            throw WindowSwitcherServiceError.missingWindowReference
        }

        application.unhide()
        application.activate(options: [])
        return application
    }
}
