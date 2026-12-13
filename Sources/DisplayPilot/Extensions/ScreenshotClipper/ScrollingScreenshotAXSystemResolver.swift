import ApplicationServices
import CoreGraphics
import Foundation

enum ScrollingScreenshotAXSystemResolver {
    typealias OperationLevel = (
        page: ScrollingScreenshotScrollOperation?,
        scrollBar: ScrollingScreenshotScrollOperation?,
        line: ScrollingScreenshotScrollOperation?
    )

    private static let pageAction = "AXScrollDownByPage"
    private static let lineAction = "AXScrollDown"
    private static let contentSizeAttribute = "AXContentSize"
    private static let minimumValueAttribute = "AXMinValue"
    private static let maximumValueAttribute = "AXMaxValue"

    static func operations(_ processIdentifier: pid_t) -> [ScrollingScreenshotScrollOperation] {
        let application = AXUIElementCreateApplication(processIdentifier)
        _ = AXUIElementSetMessagingTimeout(application, 0.25)
        let focused = elementValue(application, attribute: kAXFocusedUIElementAttribute)
        let levels = collectLevels(
            from: focused,
            levelForElement: operationLevel(for:),
            parentOf: { elementValue($0, attribute: kAXParentAttribute) }
        )
        return orderedOperations(levels: levels)
    }

    static func collectLevels<Node>(
        from focused: Node?,
        maximumDepth: Int = 32,
        levelForElement: (Node) -> OperationLevel,
        parentOf: (Node) -> Node?
    ) -> [OperationLevel] {
        guard var element = focused, maximumDepth > 0 else { return [] }
        var levels: [OperationLevel] = []
        for _ in 0..<maximumDepth {
            levels.append(levelForElement(element))
            guard let parent = parentOf(element) else { break }
            element = parent
        }
        return levels
    }

    static func orderedOperations(
        levels: [OperationLevel]
    ) -> [ScrollingScreenshotScrollOperation] {
        levels.compactMap { $0.page } +
            levels.compactMap { $0.scrollBar } +
            levels.compactMap { $0.line }
    }

    private static func operationLevel(for element: AXUIElement) -> OperationLevel {
        let actions = actionNames(element)
        let page = actions.contains(pageAction) ? actionOperation(element, action: pageAction) : nil
        let line = actions.contains(lineAction) ? actionOperation(element, action: lineAction) : nil
        let scrollBar: ScrollingScreenshotScrollOperation?
        if let candidate = elementValue(element, attribute: kAXVerticalScrollBarAttribute),
           valueIsSettable(candidate),
           scrollState(scrollArea: element, scrollBar: candidate) != nil {
            let scrollArea = element
            scrollBar = .init { [scrollArea, candidate] in
                advance(scrollArea: scrollArea, scrollBar: candidate)
            }
        } else {
            scrollBar = nil
        }
        return (page, scrollBar, line)
    }

    private static func actionOperation(
        _ element: AXUIElement,
        action: String
    ) -> ScrollingScreenshotScrollOperation {
        .init { [element, action] in
            _ = AXUIElementSetMessagingTimeout(element, 0.35)
            let error = AXUIElementPerformAction(element, action as CFString)
            return error == .success ? .advanced : .axFailure(error)
        }
    }

    private static func advance(
        scrollArea: AXUIElement,
        scrollBar: AXUIElement
    ) -> ScrollingScreenshotScrollOutcome {
        guard let state = scrollState(scrollArea: scrollArea, scrollBar: scrollBar),
              let next = ScrollingScreenshotAXScrollDriver.nextScrollValue(
                current: state.current,
                normalizedStep: state.normalizedStep,
                minimum: state.minimum,
                maximum: state.maximum
              )
        else { return .axFailure(.attributeUnsupported) }
        guard next > state.current + 0.000_001 else { return .atEnd }
        _ = AXUIElementSetMessagingTimeout(scrollBar, 0.35)
        let error = AXUIElementSetAttributeValue(
            scrollBar,
            kAXValueAttribute as CFString,
            NSNumber(value: next)
        )
        return error == .success ? .advanced : .axFailure(error)
    }

    private static func scrollState(
        scrollArea: AXUIElement,
        scrollBar: AXUIElement
    ) -> (current: Double, minimum: Double, maximum: Double, normalizedStep: Double)? {
        guard let current = numberValue(scrollBar, attribute: kAXValueAttribute)?.doubleValue,
              let viewport = sizeValue(scrollArea, attribute: kAXSizeAttribute),
              let content = sizeValue(scrollArea, attribute: contentSizeAttribute),
              let normalizedStep = ScrollingScreenshotAXScrollDriver.normalizedPageStep(
                viewportHeight: viewport.height,
                contentHeight: content.height
              )
        else { return nil }
        let minimum = numberValue(scrollBar, attribute: minimumValueAttribute)?.doubleValue ?? 0
        let maximum = numberValue(scrollBar, attribute: maximumValueAttribute)?.doubleValue ?? 1
        guard current.isFinite, minimum.isFinite, maximum.isFinite, maximum > minimum else { return nil }
        return (current, minimum, maximum, normalizedStep)
    }

    private static func valueIsSettable(_ element: AXUIElement) -> Bool {
        var settable = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(
            element,
            kAXValueAttribute as CFString,
            &settable
        ) == .success && settable.boolValue
    }

    private static func actionNames(_ element: AXUIElement) -> [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(element, &names) == .success else { return [] }
        return names as? [String] ?? []
    }

    private static func elementValue(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return AXTypeSafety.element(from: value)
    }

    private static func numberValue(_ element: AXUIElement, attribute: String) -> NSNumber? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return AXTypeSafety.number(from: value)
    }

    private static func sizeValue(_ element: AXUIElement, attribute: String) -> CGSize? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let axValue = AXTypeSafety.value(from: value, expectedType: .cgSize)
        else { return nil }
        var size = CGSize.zero
        AXValueGetValue(axValue, .cgSize, &size)
        return size
    }
}
