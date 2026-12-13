import ApplicationServices
import CoreGraphics
import Foundation

struct NativeClipboardWindowContextReader: ClipboardWindowContextReading {
    private let permissionChecker: any PermissionChecking

    init(permissionChecker: any PermissionChecking = SystemPermissionChecker()) {
        self.permissionChecker = permissionChecker
    }

    func snapshot(processIdentifier: Int32) async -> ClipboardWindowContextSnapshot? {
        let canUseAccessibility = permissionChecker.isAccessibilityTrusted(prompt: false)
        return await Task.detached(priority: .utility) {
            if let snapshot = Self.windowServerSnapshot(processIdentifier: processIdentifier) {
                guard snapshot.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false,
                      canUseAccessibility,
                      let accessibility = Self.accessibilitySnapshot(processIdentifier: processIdentifier)
                else { return snapshot }
                return ClipboardWindowContextSnapshot(
                    frame: snapshot.frame ?? accessibility.frame,
                    title: accessibility.title
                )
            }
            guard canUseAccessibility else { return nil }
            return Self.accessibilitySnapshot(processIdentifier: processIdentifier)
        }.value
    }

    private static func accessibilitySnapshot(processIdentifier: Int32) -> ClipboardWindowContextSnapshot? {
        // Runs detached: AX on our own process would render SwiftUI off-main.
        guard processIdentifier != ProcessInfo.processInfo.processIdentifier else { return nil }
        let application = AXUIElementCreateApplication(processIdentifier)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(
            application,
            kAXFocusedWindowAttribute as CFString,
            &value
        ) == .success,
        let window = AXTypeSafety.element(from: value)
        else { return nil }
        return ClipboardWindowContextSnapshot(
            frame: AXWindowHelpers.frame(of: window),
            title: AXWindowHelpers.copyString(window, attribute: kAXTitleAttribute)
        )
    }

    private static func windowServerSnapshot(processIdentifier: Int32) -> ClipboardWindowContextSnapshot? {
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else { return nil }
        for window in windows {
            guard let owner = window[kCGWindowOwnerPID as String] as? NSNumber,
                  owner.int32Value == processIdentifier,
                  (window[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
                  let bounds = window[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 16,
                  frame.height > 16
            else { continue }
            return ClipboardWindowContextSnapshot(
                frame: frame,
                title: window[kCGWindowName as String] as? String
            )
        }
        return nil
    }
}

struct NativeClipboardDisplayIdentifierResolver: ClipboardDisplayIdentifying {
    func displayIdentifier(for frame: CGRect?) async -> String? {
        await Task.detached(priority: .utility) {
            let displays = Self.snapshots()
            let cursor = CGEvent(source: nil)?.location ?? .zero
            return Self.identifier(for: frame, cursor: cursor, displays: displays)
        }.value
    }

    static func identifier(
        for frame: CGRect?,
        cursor: CGPoint,
        displays: [ClipboardDisplaySnapshot]
    ) -> String? {
        guard !displays.isEmpty else { return nil }
        if let frame,
           let match = displays
            .map({ ($0, intersectionArea($0.bounds, frame)) })
            .max(by: { $0.1 < $1.1 }),
           match.1 > 0 {
            return match.0.identifier
        }
        return displays.first(where: { $0.bounds.contains(cursor) })?.identifier
    }

    private static func snapshots() -> [ClipboardDisplaySnapshot] {
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &count) == .success, count > 0 else { return [] }
        var identifiers = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetActiveDisplayList(count, &identifiers, &count) == .success else { return [] }
        return identifiers.prefix(Int(count)).compactMap { displayID in
            guard let uuid = CGDisplayCreateUUIDFromDisplayID(displayID)?.takeRetainedValue(),
                  let identifier = CFUUIDCreateString(nil, uuid) as String?
            else { return nil }
            return ClipboardDisplaySnapshot(identifier: identifier, bounds: CGDisplayBounds(displayID))
        }
    }

    private static func intersectionArea(_ lhs: CGRect, _ rhs: CGRect) -> CGFloat {
        let intersection = lhs.intersection(rhs)
        return intersection.isNull || intersection.isEmpty ? 0 : intersection.width * intersection.height
    }
}

struct ClipboardDisplaySnapshot: Equatable, Sendable {
    var identifier: String
    var bounds: CGRect
}
