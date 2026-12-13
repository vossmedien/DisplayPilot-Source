import AppKit
import ApplicationServices
import Foundation

@MainActor
protocol SmartPasteTargetInspecting: Sendable {
    func inspect(_ destination: PasteDestinationContext, requiresFrontmost: Bool) throws -> SmartPasteTargetContext
}

@MainActor
final class SmartPasteTargetInspector: SmartPasteTargetInspecting {
    private static let messagingTimeout: Float = 0.25

    private let workspace: NSWorkspace
    private let permissionChecker: any PermissionChecking

    init(
        workspace: NSWorkspace = .shared,
        permissionChecker: any PermissionChecking = SystemPermissionChecker()
    ) {
        self.workspace = workspace
        self.permissionChecker = permissionChecker
    }

    func inspect(_ destination: PasteDestinationContext, requiresFrontmost: Bool = true) throws -> SmartPasteTargetContext {
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            throw SmartPasteError.accessibilityRequired
        }
        guard let application = NSRunningApplication(processIdentifier: destination.processIdentifier),
              application.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let bundleIdentifier = application.bundleIdentifier,
              !bundleIdentifier.isEmpty else {
            throw SmartPasteError.unsafeTarget
        }
        if requiresFrontmost,
           workspace.frontmostApplication?.processIdentifier != destination.processIdentifier {
            throw SmartPasteError.destinationChanged
        }

        let applicationElement = AXUIElementCreateApplication(destination.processIdentifier)
        _ = AXUIElementSetMessagingTimeout(applicationElement, Self.messagingTimeout)
        var focusedValue: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            applicationElement,
            kAXFocusedUIElementAttribute as CFString,
            &focusedValue
        ) == .success,
        let focusedElement = AXTypeSafety.element(from: focusedValue),
        let role = string(focusedElement, attribute: kAXRoleAttribute)
        else {
            DisplayPilotLog.clipboard.info(
                "Smart Paste target inspection failed bundle=\(bundleIdentifier, privacy: .public) stage=focusedElement"
            )
            throw SmartPasteError.unsafeTarget
        }
        _ = AXUIElementSetMessagingTimeout(focusedElement, Self.messagingTimeout)

        let subrole = string(focusedElement, attribute: kAXSubroleAttribute) ?? ""
        let securityDescription = "\(role) \(subrole)".lowercased()
        guard !securityDescription.contains("secure"),
              !securityDescription.contains("password"),
              boolean(focusedElement, attribute: "AXProtectedContent") != true,
              boolean(focusedElement, attribute: kAXEnabledAttribute) != false
        else { throw SmartPasteError.unsafeTarget }

        let targetKind = kind(for: bundleIdentifier)
        let isValueSettable = isAttributeSettable(
            focusedElement,
            attribute: kAXValueAttribute as String
        )
        let hasSingleSelectedSpreadsheetCell = hasSingleSelectedSpreadsheetCell(
            focusedElement,
            role: role
        )
        let isEditable = SmartPasteEditableTargetPolicy.allows(
            role: role,
            kind: targetKind,
            isValueSettable: isValueSettable,
            hasSingleSelectedSpreadsheetCell: hasSingleSelectedSpreadsheetCell
        )
        DisplayPilotLog.clipboard.info(
            "Smart Paste target inspected bundle=\(bundleIdentifier, privacy: .public) role=\(role, privacy: .public) subrole=\(subrole, privacy: .public) valueSettable=\(isValueSettable, privacy: .public) singleSpreadsheetCell=\(hasSingleSelectedSpreadsheetCell, privacy: .public) editable=\(isEditable, privacy: .public)"
        )
        guard isEditable else { throw SmartPasteError.unsafeTarget }

        return SmartPasteTargetContext(
            destination: destination,
            applicationName: application.localizedName ?? bundleIdentifier,
            bundleIdentifier: bundleIdentifier,
            kind: targetKind,
            focusedRole: role
        )
    }

    private func string(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    private func boolean(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return (value as? NSNumber)?.boolValue
    }

    private func isAttributeSettable(_ element: AXUIElement, attribute: String) -> Bool {
        var isSettable = DarwinBoolean(false)
        let result = AXUIElementIsAttributeSettable(
            element,
            attribute as CFString,
            &isSettable
        )
        return result == .success && isSettable.boolValue
    }

    private func hasSingleSelectedSpreadsheetCell(_ element: AXUIElement, role: String) -> Bool {
        if role == "AXCell" {
            return boolean(element, attribute: kAXSelectedAttribute as String) == true
        }
        guard role == "AXTable" else { return false }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            "AXSelectedCells" as CFString,
            &value
        ) == .success,
        let selectedCells = value as? NSArray
        else { return false }
        return selectedCells.count == 1
    }

    private func kind(for bundleIdentifier: String) -> SmartPasteTargetKind {
        let identifier = bundleIdentifier.lowercased()
        if identifier.contains("terminal") || identifier.contains("iterm") || identifier.contains("warp") {
            return .terminal
        }
        if identifier.contains("xcode") || identifier.contains("jetbrains") || identifier.contains("phpstorm") ||
            identifier.contains("visual-studio-code") || identifier.contains("zed") {
            return .ide
        }
        if identifier.contains("mail") || identifier.contains("outlook") || identifier.contains("spark") {
            return .mail
        }
        if identifier.contains("safari") || identifier.contains("chrome") || identifier.contains("chromium") ||
            identifier.contains("arc") || identifier.contains("firefox") {
            return .browserForm
        }
        if identifier.contains("numbers") || identifier.contains("excel") || identifier.contains("libreoffice") {
            return .spreadsheet
        }
        if identifier.contains("textedit") || identifier.contains("coteditor") || identifier.contains("notes") {
            return .textEditor
        }
        return .other
    }
}
