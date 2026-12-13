import AppKit
import ApplicationServices
import Foundation

struct ApplicationMenuCommandDescriptor: Equatable, Sendable {
    var id: String
    var title: String
    var path: [String]
    var isDestructive: Bool
}

enum ApplicationMenuCommandError: LocalizedError, Equatable {
    case accessibilityRequired
    case applicationUnavailable
    case commandUnavailable
    case executionFailed

    var errorDescription: String? {
        switch self {
        case .accessibilityRequired:
            L10n.string(
                "commandPalette.menu.error.permission",
                "Menübefehle benötigen Bedienungshilfen-Zugriff."
            )
        case .applicationUnavailable:
            L10n.string("commandPalette.menu.error.application", "Die Ziel-App ist nicht mehr verfügbar.")
        case .commandUnavailable:
            L10n.string("commandPalette.menu.error.command", "Der Menübefehl ist nicht mehr verfügbar.")
        case .executionFailed:
            L10n.string("commandPalette.menu.error.execution", "Die Ziel-App hat den Menübefehl nicht angenommen.")
        }
    }
}

struct ApplicationMenuCommandService: Sendable {
    private static let maximumNodes = 600
    private static let maximumCommands = 180
    private let permissionChecker: any PermissionChecking

    init(permissionChecker: any PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
    }

    func discover(in application: DisplayPilotCommandApplicationContext) -> [ApplicationMenuCommandDescriptor] {
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else { return [] }
        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        _ = AXUIElementSetMessagingTimeout(appElement, 0.2)
        guard let menuBar = elementValue(appElement, attribute: kAXMenuBarAttribute) else { return [] }

        var result: [ApplicationMenuCommandDescriptor] = []
        var visited = 0
        walk(menuBar, path: [], depth: 0, visited: &visited, result: &result)
        return result
    }

    @MainActor
    func perform(_ target: ApplicationMenuCommandTarget) throws {
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            throw ApplicationMenuCommandError.accessibilityRequired
        }
        guard let application = NSRunningApplication(processIdentifier: target.processIdentifier),
              !application.isTerminated,
              application.bundleIdentifier == target.bundleIdentifier
        else { throw ApplicationMenuCommandError.applicationUnavailable }

        application.unhide()
        _ = application.activate(options: [])
        let appElement = AXUIElementCreateApplication(target.processIdentifier)
        _ = AXUIElementSetMessagingTimeout(appElement, 0.35)
        _ = AXUIElementSetAttributeValue(
            appElement,
            kAXFrontmostAttribute as CFString,
            kCFBooleanTrue
        )
        var visited = 0
        guard let menuBar = elementValue(appElement, attribute: kAXMenuBarAttribute),
              let command = find(menuBar, targetPath: target.menuPath, path: [], depth: 0, visited: &visited)
        else { throw ApplicationMenuCommandError.commandUnavailable }
        guard AXUIElementPerformAction(command, kAXPressAction as CFString) == .success else {
            throw ApplicationMenuCommandError.executionFailed
        }
    }

    private func walk(
        _ element: AXUIElement,
        path: [String],
        depth: Int,
        visited: inout Int,
        result: inout [ApplicationMenuCommandDescriptor]
    ) {
        guard !Task.isCancelled,
              depth <= 6,
              visited < Self.maximumNodes,
              result.count < Self.maximumCommands
        else { return }
        visited += 1
        let role = stringValue(element, attribute: kAXRoleAttribute) ?? ""
        let title = cleanedTitle(stringValue(element, attribute: kAXTitleAttribute))
        var childPath = path
        if role == kAXMenuBarItemRole as String, let title {
            childPath.append(title)
        } else if role == kAXMenuItemRole as String, let title {
            let itemPath = path + [title]
            if booleanValue(element, attribute: kAXEnabledAttribute) != false,
               !isSeparator(title) {
                result.append(ApplicationMenuCommandDescriptor(
                    id: stableID(itemPath),
                    title: title,
                    path: itemPath,
                    isDestructive: isDestructive(title)
                ))
            }
            childPath = itemPath
        }
        for child in children(of: element) {
            walk(child, path: childPath, depth: depth + 1, visited: &visited, result: &result)
            if result.count >= Self.maximumCommands { return }
        }
    }

    private func find(
        _ element: AXUIElement,
        targetPath: [String],
        path: [String],
        depth: Int,
        visited: inout Int
    ) -> AXUIElement? {
        guard depth <= 6, visited < Self.maximumNodes else { return nil }
        visited += 1
        let role = stringValue(element, attribute: kAXRoleAttribute) ?? ""
        let title = cleanedTitle(stringValue(element, attribute: kAXTitleAttribute))
        var childPath = path
        if role == kAXMenuBarItemRole as String, let title {
            childPath.append(title)
        } else if role == kAXMenuItemRole as String, let title {
            childPath.append(title)
            if childPath == targetPath { return element }
        }
        for child in children(of: element) {
            if let match = find(
                child,
                targetPath: targetPath,
                path: childPath,
                depth: depth + 1,
                visited: &visited
            ) { return match }
        }
        return nil
    }

    private func stableID(_ path: [String]) -> String {
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in path.joined(separator: "\u{1f}").utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return String(hash, radix: 16)
    }

    private func isDestructive(_ title: String) -> Bool {
        let folded = title.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: .current
        ).lowercased()
        return [
            "delete", "erase", "remove", "reset", "quit", "discard",
            "loschen", "entfernen", "zurucksetzen", "beenden", "verwerfen"
        ].contains(where: folded.hasPrefix)
    }

    private func isSeparator(_ title: String) -> Bool {
        title.allSatisfy { $0 == "-" || $0 == "—" || $0.isWhitespace }
    }

    private func cleanedTitle(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty, trimmed.count <= 160, !trimmed.contains("\n") else { return nil }
        return trimmed
    }

    private func children(of element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else {
            return []
        }
        return AXTypeSafety.elements(from: value) ?? []
    }

    private func elementValue(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return AXTypeSafety.element(from: value)
    }

    private func stringValue(_ element: AXUIElement, attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    private func booleanValue(_ element: AXUIElement, attribute: String) -> Bool? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value else { return nil }
        if CFGetTypeID(value) == CFBooleanGetTypeID() {
            return CFBooleanGetValue(unsafeDowncast(value, to: CFBoolean.self))
        }
        return AXTypeSafety.number(from: value)?.boolValue
    }
}
