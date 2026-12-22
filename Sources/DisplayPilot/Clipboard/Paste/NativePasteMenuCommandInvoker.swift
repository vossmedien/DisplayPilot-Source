import ApplicationServices
import Foundation

@MainActor
protocol ClipboardPasteMenuCommandInvoking {
    func invokePaste(in processIdentifier: Int32) async -> Bool
}

struct NativePasteMenuCommandInvoker: ClipboardPasteMenuCommandInvoking {
    func invokePaste(in processIdentifier: Int32) async -> Bool {
        await Task.detached(priority: .userInitiated) {
            Self.invokePasteSynchronously(in: processIdentifier)
        }.value
    }

    nonisolated static func isPasteCommand(
        virtualKey: Int?,
        commandCharacter: String?,
        modifiers: UInt32?,
        isEnabled: Bool
    ) -> Bool {
        guard isEnabled, modifiers == 0 else {
            return false
        }
        // The character is layout independent; the key code only stands in without one.
        if let commandCharacter, !commandCharacter.isEmpty {
            return commandCharacter.caseInsensitiveCompare("v") == .orderedSame
        }
        let keyV = KeyboardLayoutCharacterTranslator.shared.commandKeyCode(for: "v", ansi: 9)
        return virtualKey == Int(keyV)
    }

    private nonisolated static func invokePasteSynchronously(in processIdentifier: Int32) -> Bool {
        let application = AXUIElementCreateApplication(processIdentifier)
        _ = AXUIElementSetMessagingTimeout(application, 0.25)
        guard booleanValue(application, attribute: kAXFrontmostAttribute) == true,
              let menuBar = copyElement(application, attribute: kAXMenuBarAttribute)
        else {
            return false
        }

        var queue: [(element: AXUIElement, depth: Int)] = [(menuBar, 0)]
        var queueIndex = 0
        var visitedNodeCount = 0
        while queueIndex < queue.count, visitedNodeCount < 512 {
            let node = queue[queueIndex]
            queueIndex += 1
            visitedNodeCount += 1
            if isPasteMenuItem(node.element),
               booleanValue(application, attribute: kAXFrontmostAttribute) == true,
               AXUIElementPerformAction(node.element, kAXPressAction as CFString) == .success {
                return true
            }
            guard node.depth < 4 else { continue }
            queue.append(contentsOf: children(of: node.element).map {
                (element: $0, depth: node.depth + 1)
            })
        }
        return false
    }

    private nonisolated static func isPasteMenuItem(_ element: AXUIElement) -> Bool {
        guard stringValue(element, attribute: kAXRoleAttribute) == kAXMenuItemRole as String else {
            return false
        }
        return isPasteCommand(
            virtualKey: numberValue(element, attribute: kAXMenuItemCmdVirtualKeyAttribute)?.intValue,
            commandCharacter: stringValue(element, attribute: kAXMenuItemCmdCharAttribute),
            modifiers: numberValue(element, attribute: kAXMenuItemCmdModifiersAttribute)?.uint32Value,
            isEnabled: booleanValue(element, attribute: kAXEnabledAttribute) ?? false
        )
    }

    private nonisolated static func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else {
            return []
        }
        return AXTypeSafety.elements(from: value) ?? []
    }

    private nonisolated static func copyElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return AXTypeSafety.element(from: value)
    }

    private nonisolated static func stringValue(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private nonisolated static func numberValue(_ element: AXUIElement, attribute: String) -> NSNumber? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return AXTypeSafety.number(from: value)
    }

    private nonisolated static func booleanValue(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value
        else {
            return nil
        }
        if CFGetTypeID(value) == CFBooleanGetTypeID() {
            return CFBooleanGetValue(unsafeDowncast(value, to: CFBoolean.self))
        }
        return AXTypeSafety.number(from: value)?.boolValue
    }
}
