import ApplicationServices

enum AXTypeSafety {
    static func element(from value: CFTypeRef?) -> AXUIElement? {
        guard let value,
              CFGetTypeID(value) == AXUIElementGetTypeID()
        else {
            return nil
        }

        return unsafeDowncast(value, to: AXUIElement.self)
    }

    static func elements(from value: CFTypeRef?) -> [AXUIElement]? {
        guard let values = value as? [AnyObject] else {
            return nil
        }

        var elements: [AXUIElement] = []
        elements.reserveCapacity(values.count)
        for value in values {
            guard let element = element(from: value) else {
                return nil
            }
            elements.append(element)
        }
        return elements
    }

    static func value(from value: CFTypeRef?, expectedType: AXValueType? = nil) -> AXValue? {
        guard let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }

        let axValue = unsafeDowncast(value, to: AXValue.self)
        guard expectedType.map({ AXValueGetType(axValue) == $0 }) ?? true else {
            return nil
        }
        return axValue
    }

    static func number(from value: CFTypeRef?) -> NSNumber? {
        guard let value,
              CFGetTypeID(value) == CFNumberGetTypeID()
        else {
            return nil
        }
        return value as? NSNumber
    }
}
