import ApplicationServices
import CoreGraphics
import Foundation

enum AXWindowHelpers {
    static func copyString(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else {
            return nil
        }

        return value as? String
    }

    static func bool(_ element: AXUIElement, attribute: String) -> Bool {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success, let bool = value as? Bool else {
            return false
        }

        return bool
    }

    static func integer(_ element: AXUIElement, attribute: String) -> Int? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success else {
            return nil
        }
        return AXTypeSafety.number(from: value)?.intValue
    }

    @discardableResult
    static func setBool(_ value: Bool, element: AXUIElement, attribute: String) -> Bool {
        AXUIElementSetAttributeValue(element, attribute as CFString, value as CFTypeRef) == .success
    }

    static func frame(of element: AXUIElement) -> CGRect? {
        guard let position = point(element, attribute: kAXPositionAttribute),
              let size = size(element, attribute: kAXSizeAttribute)
        else {
            return nil
        }

        return CGRect(origin: position, size: size)
    }

    private static func point(_ element: AXUIElement, attribute: String) -> CGPoint? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success,
              let axValue = AXTypeSafety.value(from: value, expectedType: .cgPoint)
        else {
            return nil
        }

        var point = CGPoint.zero
        AXValueGetValue(axValue, .cgPoint, &point)
        return point
    }

    private static func size(_ element: AXUIElement, attribute: String) -> CGSize? {
        var value: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        guard result == .success,
              let axValue = AXTypeSafety.value(from: value, expectedType: .cgSize)
        else {
            return nil
        }

        var size = CGSize.zero
        AXValueGetValue(axValue, .cgSize, &size)
        return size
    }
}

extension CGRect {
    func displayPilotApproxEquals(_ other: CGRect) -> Bool {
        abs(minX - other.minX) <= 3 &&
            abs(minY - other.minY) <= 3 &&
            abs(width - other.width) <= 6 &&
            abs(height - other.height) <= 6
    }
}
