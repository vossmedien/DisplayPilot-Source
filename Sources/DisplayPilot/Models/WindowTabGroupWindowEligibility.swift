import ApplicationServices
import Foundation

enum WindowTabGroupWindowEligibility {
    nonisolated static func includes(
        role: String?,
        subrole: String?,
        isMinimized: Bool,
        canSetMinimized: Bool
    ) -> Bool {
        guard role == kAXWindowRole else { return false }
        if subrole == nil || subrole == kAXStandardWindowSubrole {
            return true
        }

        // Compatibility bridge for groups created by the former minimize-based
        // implementation. Some document apps temporarily expose a minimized
        // standard document as AXDialog. It may be resolved only while already
        // minimized and writable; after restoration the transition requires it
        // to converge back to a standard window before joining the live stack.
        return subrole == kAXDialogSubrole && isMinimized && canSetMinimized
    }

    static func includes(_ window: AXUIElement) -> Bool {
        var canSetMinimized = DarwinBoolean(false)
        let settableResult = AXUIElementIsAttributeSettable(
            window,
            kAXMinimizedAttribute as CFString,
            &canSetMinimized
        )
        return includes(
            role: AXWindowHelpers.copyString(window, attribute: kAXRoleAttribute),
            subrole: AXWindowHelpers.copyString(window, attribute: kAXSubroleAttribute),
            isMinimized: AXWindowHelpers.bool(window, attribute: kAXMinimizedAttribute),
            canSetMinimized: settableResult == .success && canSetMinimized.boolValue
        )
    }
}
