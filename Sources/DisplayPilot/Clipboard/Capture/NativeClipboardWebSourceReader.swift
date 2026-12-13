import ApplicationServices
import Foundation

protocol ClipboardWebSourceReading: Sendable {
    func webURL(processIdentifier: Int32) async -> String?
}

/// Reads document metadata from the focused window; never inspects copied text,
/// links, address-field contents, background windows or browser history.
struct NativeClipboardWebSourceReader: ClipboardWebSourceReading {
    func webURL(processIdentifier: Int32) async -> String? {
        // AX requests to our own process are answered synchronously on the
        // calling thread; from this background task that walks SwiftUI's
        // accessibility tree off the main thread and traps. DisplayPilot is
        // never a web source anyway.
        guard AXIsProcessTrusted(),
              processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let task = Task.detached(priority: .utility) {
            Self.read(processIdentifier: processIdentifier)
        }
        return await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
    }

    private static func read(processIdentifier: Int32) -> String? {
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.05)
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(250))
        // Firefox materializes its document tree when the application role is read.
        _ = string(application, kAXRoleAttribute)
        guard let window = element(application, kAXFocusedWindowAttribute) else { return nil }
        let initialDocument = string(window, kAXDocumentAttribute)
        let candidate: String?
        var webArea: AXUIElement?
        if let document = ClipboardSourceURL.sanitized(initialDocument) {
            candidate = document
        } else {
            let match: (url: String, node: AXUIElement)?
            switch focusedWebArea(application: application, window: window) {
            case .match(let url, let node): match = (url, node)
            case .rejected: match = nil
            case .none: match = webAreaURL(window: window, deadline: deadline)
            }
            candidate = match?.url
            webArea = match?.node
        }
        guard !Task.isCancelled, ContinuousClock.now < deadline,
              let currentWindow = element(application, kAXFocusedWindowAttribute),
              CFEqual(window, currentWindow),
              string(currentWindow, kAXDocumentAttribute) == initialDocument
        else { return nil }
        if let webArea, ClipboardSourceURL.sanitized(string(webArea, kAXURLAttribute)) != candidate { return nil }
        return candidate
    }

    private enum FocusedWebArea {
        case none, rejected
        case match(url: String, node: AXUIElement)
    }

    /// The copy selection lives in the focused page, so its outermost web area
    /// identifies the tab even when sidebars or split views make the tree large.
    private static func focusedWebArea(application: AXUIElement, window: AXUIElement) -> FocusedWebArea {
        guard var node = element(application, kAXFocusedUIElementAttribute) else { return .none }
        var outermost: AXUIElement?
        for _ in 0..<64 {
            let role = string(node, kAXRoleAttribute)
            if role == "AXWebArea" { outermost = node }
            if role == kAXWindowRole {
                guard CFEqual(node, window), let outermost else { return .none }
                guard let url = ClipboardSourceURL.sanitized(string(outermost, kAXURLAttribute)) else { return .rejected }
                return .match(url: url, node: outermost)
            }
            guard let parent = element(node, kAXParentAttribute) else { return .none }
            node = parent
        }
        return .none
    }

    private static func webAreaURL(
        window: AXUIElement, deadline: ContinuousClock.Instant
    ) -> (url: String, node: AXUIElement)? {
        var queue: [(AXUIElement, Int)] = [(window, 0)]
        var index = 0
        var match: (url: String, node: AXUIElement)?
        while index < queue.count {
            guard !Task.isCancelled, ContinuousClock.now < deadline, index < 160 else { return nil }
            let (node, depth) = queue[index]
            index += 1
            if string(node, kAXRoleAttribute) == "AXWebArea" {
                // Do not descend into page content or nested frames.
                if let url = ClipboardSourceURL.sanitized(string(node, kAXURLAttribute)) {
                    guard match == nil else { return nil }
                    match = (url, node)
                } else {
                    return nil
                }
                continue
            }
            // Refuse incomplete trees instead of guessing among split-view tabs.
            guard depth < 12 else { return nil }
            var count: CFIndex = 0
            guard AXUIElementGetAttributeValueCount(node, kAXChildrenAttribute as CFString, &count) == .success,
                  count > 0 else { continue }
            guard queue.count + count <= 160 else { return nil }
            var value: CFArray?
            guard AXUIElementCopyAttributeValues(node, kAXChildrenAttribute as CFString, 0, count, &value) == .success,
                  let children = value as? [AXUIElement] else { return nil }
            queue.append(contentsOf: children.map { ($0, depth + 1) })
        }
        return match
    }

    private static func element(_ node: AXUIElement, _ attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, attribute as CFString, &value) == .success else { return nil }
        return AXTypeSafety.element(from: value)
    }

    private static func string(_ node: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(node, attribute as CFString, &value) == .success else { return nil }
        if let url = value as? URL { return url.absoluteString }
        return value as? String
    }
}
