import ApplicationServices
import Foundation

actor NativeClipboardTextExpansionSecurityService: ClipboardTextExpansionSecurityChecking {
    private let permissionChecker: any PermissionChecking

    init(permissionChecker: any PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
    }

    func allowsExpansion(in destination: ClipboardTextExpansionDestination) -> Bool {
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else { return false }
        let application = AXUIElementCreateApplication(destination.processIdentifier)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        ) == .success,
        let focusedElement = AXTypeSafety.element(from: focusedValue),
        let role = copyString(focusedElement, attribute: kAXRoleAttribute)
        else { return false }

        let subrole = copyString(focusedElement, attribute: kAXSubroleAttribute) ?? ""
        let securityDescription = "\(role) \(subrole)".lowercased()
        guard !securityDescription.contains("secure"),
              !securityDescription.contains("password"),
              !copyBoolean(focusedElement, attribute: "AXProtectedContent")
        else { return false }

        if let enabled = copyOptionalBoolean(focusedElement, attribute: kAXEnabledAttribute), !enabled {
            return false
        }

        let editableRoles = Set([
            kAXTextFieldRole as String,
            kAXTextAreaRole as String,
            kAXComboBoxRole as String
        ])
        guard editableRoles.contains(role) else { return false }

        var isSettable = DarwinBoolean(false)
        let settableResult = AXUIElementIsAttributeSettable(
            focusedElement,
            kAXValueAttribute as CFString,
            &isSettable
        )
        return settableResult == .success && isSettable.boolValue
    }

    private func copyString(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private func copyBoolean(_ element: AXUIElement, attribute: String) -> Bool {
        copyOptionalBoolean(element, attribute: attribute) ?? false
    }

    private func copyOptionalBoolean(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return (value as? NSNumber)?.boolValue
    }
}
