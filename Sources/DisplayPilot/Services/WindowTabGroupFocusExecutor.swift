import ApplicationServices
import CoreGraphics
import Foundation

struct WindowTabGroupFocusRequest: @unchecked Sendable {
    let selectedWindow: AXUIElement
    let selectedWindowID: CGWindowID
    let processIdentifier: pid_t
    let stackWindowIDs: Set<CGWindowID>
}

/// Converges foreign-process focus without blocking DisplayPilot's main actor.
/// Chromium can acknowledge AXRaise before AXFocusedWindow, so every mutation
/// is treated as an attempt and only readback plus WindowServer order commits.
final class WindowTabGroupFocusExecutor: @unchecked Sendable {
    private let queue = DispatchQueue(
        label: "de.vossmedien.DisplayPilot.window-tab-focus",
        qos: .userInteractive
    )

    func focus(
        _ request: WindowTabGroupFocusRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) async -> Bool {
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                queue.async {
                    continuation.resume(returning: Self.perform(
                        request,
                        cancellation: cancellation
                    ))
                }
            }
        } onCancel: {
            cancellation.cancel()
        }
    }

    private static func perform(
        _ request: WindowTabGroupFocusRequest,
        cancellation: WindowTabGroupAXTransactionCancellation
    ) -> Bool {
        guard !cancellation.isCancelled else { return false }
        let application = AXUIElementCreateApplication(request.processIdentifier)
        WindowTabGroupAXTransactionSupport.configure(application)
        WindowTabGroupAXTransactionSupport.configure(request.selectedWindow)

        for attempt in 0..<12 {
            guard !cancellation.isCancelled else { return false }
            _ = AXWindowHelpers.setBool(
                true,
                element: application,
                attribute: kAXFrontmostAttribute
            )
            guard !cancellation.isCancelled else { return false }
            _ = AXUIElementPerformAction(
                request.selectedWindow,
                kAXRaiseAction as CFString
            )
            guard !cancellation.isCancelled else { return false }
            _ = AXUIElementSetAttributeValue(
                application,
                kAXFocusedWindowAttribute as CFString,
                request.selectedWindow
            )
            guard !cancellation.isCancelled else { return false }
            _ = AXWindowHelpers.setBool(
                true,
                element: request.selectedWindow,
                attribute: kAXMainAttribute
            )
            guard !cancellation.isCancelled else { return false }
            _ = AXWindowHelpers.setBool(
                true,
                element: request.selectedWindow,
                attribute: kAXFocusedAttribute
            )

            guard !cancellation.isCancelled else { return false }
            if focusedWindowMatches(request, application: application),
               selectedWindowIsFrontmost(request) {
                return true
            }
            if attempt < 11 {
                Thread.sleep(forTimeInterval: 0.025)
            }
        }
        return false
    }

    private static func focusedWindowMatches(
        _ request: WindowTabGroupFocusRequest,
        application: AXUIElement
    ) -> Bool {
        guard AXWindowHelpers.bool(application, attribute: kAXFrontmostAttribute)
        else { return false }

        var rawValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application,
            kAXFocusedWindowAttribute as CFString,
            &rawValue
        ) == .success,
              let focusedWindow = AXTypeSafety.element(from: rawValue)
        else { return false }

        return CFEqual(focusedWindow, request.selectedWindow) ||
            AXWindowIdentifierResolver.elementWindowID(for: focusedWindow) ==
                request.selectedWindowID
    }

    private static func selectedWindowIsFrontmost(
        _ request: WindowTabGroupFocusRequest
    ) -> Bool {
        guard request.stackWindowIDs.count > 1 else { return true }
        guard let rawWindows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return false }

        let orderedWindowIDs = rawWindows.compactMap { rawWindow in
            (rawWindow[kCGWindowNumber as String] as? NSNumber)?.uint32Value
        }
        guard let selectedIndex = orderedWindowIDs.firstIndex(
            of: request.selectedWindowID
        ) else { return false }

        return request.stackWindowIDs
            .subtracting([request.selectedWindowID])
            .allSatisfy { windowID in
                guard let index = orderedWindowIDs.firstIndex(of: windowID)
                else { return true }
                return selectedIndex < index
            }
    }
}
