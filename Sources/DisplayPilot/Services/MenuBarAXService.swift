import AppKit
import ApplicationServices
import Foundation

enum MenuBarControlError: LocalizedError, Equatable {
    case accessibilityPermissionRequired
    case itemNotFound
    case itemCannotBeActivated
    case eventCreationFailed
    case managedSectionUnavailable

    var errorDescription: String? {
        switch self {
        case .accessibilityPermissionRequired:
            L10n.string(
                "menuBar.error.accessibilityRequired",
                "Für die Erkennung und Bedienung fremder Statussymbole wird Bedienungshilfen-Zugriff benötigt."
            )
        case .itemNotFound:
            L10n.string("menuBar.error.itemNotFound", "Das Statussymbol ist derzeit nicht erreichbar.")
        case .itemCannotBeActivated:
            L10n.string("menuBar.error.itemCannotBeActivated", "Das Statussymbol hat den Klick nicht angenommen.")
        case .eventCreationFailed:
            L10n.string("menuBar.error.eventCreationFailed", "Der Verschiebevorgang konnte nicht gestartet werden.")
        case .managedSectionUnavailable:
            L10n.string("menuBar.error.managedSectionUnavailable", "Der verwaltete Bereich ist noch nicht bereit.")
        }
    }
}

// Discovery must not inherit MainActor from the activation-only protocol.
nonisolated final class MenuBarAXService: MenuBarItemDiscovering, MenuBarItemActivating, @unchecked Sendable {
    struct RuntimeElement {
        let element: AXUIElement
        let frame: CGRect
        let displayID: String?
    }

    struct Candidate {
        let element: AXUIElement
        let ownerBundleIdentifier: String
        let ownerName: String
        let title: String
        let accessibilityIdentifier: String?
        let applicationURL: URL?
        let frame: CGRect
        let displayID: String?
        let isSystemItem: Bool

        var semanticKey: String {
            let value = accessibilityIdentifier ?? title
            return value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        }
    }

    private let permissionChecker: PermissionChecking
    private var runtimeElementsByID: [String: [RuntimeElement]] = [:]
    private let runtimeLock = NSLock()

    init(permissionChecker: PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
    }

    @concurrent
    func discoverItems() async throws -> [MenuBarItemDescriptor] {
        try Task.checkCancellation()
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            runtimeLock.withLock { runtimeElementsByID = [:] }
            throw MenuBarControlError.accessibilityPermissionRequired
        }
        let displayGeometries = MenuBarAXDisplayGeometry.current()
        let discoveredCandidates = try NSWorkspace.shared.runningApplications
            .filter { !$0.isTerminated }
            .flatMap { application in
                try Task.checkCancellation()
                return candidates(for: application, displayGeometries: displayGeometries)
            }
        let grouped = groupReplicatedCandidates(discoveredCandidates)
        try runtimeLock.withLock {
            try Task.checkCancellation()
            runtimeElementsByID = grouped.runtimeElements
        }
        return grouped.descriptors.sorted { lhs, rhs in
            let ownerOrder = lhs.ownerName.localizedStandardCompare(rhs.ownerName)
            if ownerOrder != .orderedSame {
                return ownerOrder == .orderedAscending
            }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    @MainActor
    func activateItem(id: String) throws {
        guard permissionChecker.isAccessibilityTrusted(prompt: false) else {
            throw MenuBarControlError.accessibilityPermissionRequired
        }
        guard let elements = runtimeLock.withLock({ runtimeElementsByID[id] }), !elements.isEmpty else {
            throw MenuBarControlError.itemNotFound
        }

        let geometries = WindowDragSnapScreenGeometry.current()
        let mouseInQuartz = WindowDragSnapCoordinateMapper.quartzPoint(
            fromAppKit: NSEvent.mouseLocation,
            geometries: geometries
        )
        let selected = elements.min { lhs, rhs in
            lhs.frame.menuBarCenter.distanceSquared(to: mouseInQuartz) < rhs.frame.menuBarCenter.distanceSquared(to: mouseInQuartz)
        } ?? elements[0]

        if AXUIElementPerformAction(selected.element, kAXPressAction as CFString) == .success {
            return
        }

        let currentFrame = AXWindowHelpers.frame(of: selected.element) ?? selected.frame
        try postClick(at: CGPoint(x: currentFrame.midX, y: currentFrame.midY))
    }

    private func candidates(
        for application: NSRunningApplication,
        displayGeometries: [MenuBarAXDisplayGeometry]
    ) -> [Candidate] {
        let bundleIdentifier = application.bundleIdentifier ?? "pid.\(application.processIdentifier)"
        guard bundleIdentifier != Bundle.main.bundleIdentifier else {
            return []
        }

        let appElement = AXUIElementCreateApplication(application.processIdentifier)
        guard let extrasMenuBar = copyElement(appElement, attribute: "AXExtrasMenuBar") else {
            return []
        }

        let elements = actionableChildren(of: extrasMenuBar, depth: 0)
        return elements.compactMap { element in
            guard let frame = AXWindowHelpers.frame(of: element),
                  frame.width >= 4,
                  frame.height >= 4,
                  frame.height <= 80
            else {
                return nil
            }

            let identifier = cleanedString(AXWindowHelpers.copyString(element, attribute: kAXIdentifierAttribute))
            let title = resolvedTitle(for: element, fallback: application.localizedName ?? bundleIdentifier)
            return Candidate(
                element: element,
                ownerBundleIdentifier: bundleIdentifier,
                ownerName: application.localizedName ?? bundleIdentifier,
                title: title,
                accessibilityIdentifier: identifier,
                applicationURL: application.bundleURL,
                frame: frame,
                displayID: displayGeometries.bestDisplayID(for: frame),
                isSystemItem: bundleIdentifier.hasPrefix("com.apple.")
            )
        }
    }

    private func actionableChildren(of element: AXUIElement, depth: Int) -> [AXUIElement] {
        let role = AXWindowHelpers.copyString(element, attribute: kAXRoleAttribute) ?? ""
        if role == kAXMenuBarItemRole as String || role == kAXButtonRole as String {
            return [element]
        }
        guard depth < 4 else {
            return []
        }
        return copyElements(element, attribute: kAXChildrenAttribute).flatMap {
            actionableChildren(of: $0, depth: depth + 1)
        }
    }

    private func resolvedTitle(for element: AXUIElement, fallback: String) -> String {
        let attributes = [kAXDescriptionAttribute, kAXHelpAttribute, kAXTitleAttribute]
        for attribute in attributes {
            if let value = cleanedString(AXWindowHelpers.copyString(element, attribute: attribute)) {
                let title = Self.presentationTitle(candidate: value, fallback: fallback)
                if title != fallback {
                    return title
                }
            }
        }
        return fallback
    }

    nonisolated static func presentationTitle(candidate: String, fallback: String) -> String {
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        let genericTitles = ["statusitem", "status item", "menu bar item", "menüleistenobjekt"]
        guard !trimmed.isEmpty,
              trimmed.count <= 60,
              !trimmed.contains("@"),
              !trimmed.contains("\n"),
              !genericTitles.contains(trimmed.lowercased())
        else {
            return fallback
        }
        return trimmed
    }

    private func copyElement(_ element: AXUIElement, attribute: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let copiedElement = AXTypeSafety.element(from: value)
        else {
            return nil
        }
        return copiedElement
    }

    private func copyElements(_ element: AXUIElement, attribute: String) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let array = AXTypeSafety.elements(from: value)
        else {
            return []
        }
        return array
    }

    private func cleanedString(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    nonisolated static func stableID(bundleIdentifier: String, semanticKey: String, occurrence: Int) -> String {
        let source = "\(bundleIdentifier.lowercased())|\(semanticKey)|\(occurrence)"
        var hash: UInt64 = 14_695_981_039_346_656_037
        for byte in source.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1_099_511_628_211
        }
        return "\(bundleIdentifier.lowercased())#\(String(hash, radix: 16))#\(occurrence)"
    }
}

private extension CGPoint {
    func distanceSquared(to other: CGPoint) -> CGFloat {
        let deltaX = x - other.x
        let deltaY = y - other.y
        return deltaX * deltaX + deltaY * deltaY
    }
}
