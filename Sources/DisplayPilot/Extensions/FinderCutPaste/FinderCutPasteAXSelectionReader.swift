import ApplicationServices
import Foundation

struct FinderCutPasteAXSelectionReader {
    func selectedFileURLs(startingAt focusedElement: AXUIElement) -> [URL] {
        guard let selectedElements = selectedElements(startingAt: focusedElement) else {
            return []
        }
        return selectedElements.compactMap { firstFileURL(in: $0, maximumDepth: 3) }
    }

    private func selectedElements(startingAt focusedElement: AXUIElement) -> [AXUIElement]? {
        var candidate: AXUIElement? = focusedElement
        for _ in 0..<6 {
            guard let element = candidate else { break }
            if let selected = copyElements(
                element,
                attribute: kAXSelectedChildrenAttribute
            ), !selected.isEmpty {
                return selected
            }
            candidate = copyElement(element, attribute: kAXParentAttribute)
        }
        return nil
    }

    private func firstFileURL(in root: AXUIElement, maximumDepth: Int) -> URL? {
        var queue: [(element: AXUIElement, depth: Int)] = [(root, 0)]
        var index = 0
        while index < queue.count {
            let candidate = queue[index]
            index += 1
            if let url = copyFileURL(candidate.element) { return url }
            guard candidate.depth < maximumDepth,
                  let children = copyElements(
                    candidate.element,
                    attribute: kAXChildrenAttribute
                  )
            else { continue }
            queue.append(contentsOf: children.map { ($0, candidate.depth + 1) })
        }
        return nil
    }

    private func copyElements(_ element: AXUIElement, attribute: String) -> [AXUIElement]? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return AXTypeSafety.elements(from: value)
    }

    private func copyElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return AXTypeSafety.element(from: value)
    }

    private func copyFileURL(_ element: AXUIElement) -> URL? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            element,
            kAXURLAttribute as CFString,
            &value
        ) == .success else { return nil }
        if let url = value as? URL, url.isFileURL { return url }
        guard let rawValue = value as? String,
              let url = URL(string: rawValue),
              url.isFileURL
        else { return nil }
        return url
    }
}
